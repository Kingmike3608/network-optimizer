#!/bin/bash
# Do the skill's network fixes make web pages load faster? (macOS)
#  W1: DNS. Times lookups on the current resolver vs the ones the skill suggests. Changes no settings.
#  W2: Focus mode. Times page loads while a big download competes for bandwidth,
#      with and without focus mode on the page loader.
# Usage: bash tests/web-experiments.sh   (~2 min; W2 downloads ~1-3 GB, avoid on metered connections)
S="$(cd "$(dirname "$0")/.." && pwd)/.claude/skills/network-optimizer/scripts"
TMP=$(mktemp -d); PIDS=()
cleanup() { kill "${PIDS[@]}" 2>/dev/null; bash "$S/focus.sh" stop >/dev/null 2>&1; rm -rf "$TMP"; }
trap cleanup EXIT

# 30 popular sites, so most lookups are realistic (cached by big resolvers, like real browsing)
SITES="google.com youtube.com facebook.com wikipedia.org amazon.com reddit.com instagram.com linkedin.com
netflix.com apple.com microsoft.com github.com stackoverflow.com nytimes.com bbc.com cnn.com espn.com
twitch.tv spotify.com zoom.us dropbox.com paypal.com ebay.com imdb.com yahoo.com bing.com pinterest.com
tiktok.com quora.com weather.com"

echo "== W1: DNS lookup time per resolver (30 sites, median and 90th percentile)"
CUR=$(scutil --dns | awk '/nameserver\[/{print $3}' | grep -v : | head -1)
for R in "$CUR" 1.1.1.1 8.8.8.8 9.9.9.9; do
  for d in $SITES; do dig +tries=1 +time=3 @"$R" "$d" A | awk '/Query time:/{print $4}'; done | sort -n > "$TMP/dns"
  n=$(wc -l < "$TMP/dns" | tr -d ' ')
  printf "  %-15s median %4s ms   p90 %4s ms   (%s/30 answered)%s\n" "$R" \
    "$(sed -n "$(( (n+1)/2 ))p" "$TMP/dns")" "$(sed -n "$(( n*9/10 ))p" "$TMP/dns")" "$n" "$([ "$R" = "$CUR" ] && echo "  <- current")"
done

if [ -n "$(dig +short +time=2 +tries=1 example.com @192.0.2.53 | grep -E '^[0-9.]+$')" ]; then
  echo "  NOTE: DNS is intercepted on this network (reserved address 192.0.2.53 answered), so every"
  echo "        resolver above is really the router/ISP. Switching DNS servers would change nothing here."
fi

echo
echo "== W2: page loads with a competing download, with and without focus mode"
# Page loader: fetches each page's HTML on a fresh connection (DNS + connect + TLS + download),
# prints "<epoch> <seconds>". One process, so focus mode can target it.
cat > "$TMP/loader.py" <<'EOF'
import time, urllib.request, ssl, sys
# Sites that allow scripted fetches (nytimes, reddit, stackoverflow, npr block them).
sites = ["https://www.wikipedia.org", "https://www.apple.com", "https://github.com", "https://www.bbc.com",
         "https://www.mozilla.org", "https://www.cloudflare.com", "https://www.python.org", "https://www.w3.org",
         "https://news.ycombinator.com"]
# python.org builds ship without root certificates; use macOS's bundle.
ctx = ssl.create_default_context(cafile="/etc/ssl/cert.pem"); end = time.time() + float(sys.argv[1])
while time.time() < end:
    for u in sites:
        t = time.time()
        try:
            req = urllib.request.Request(u, headers={"User-Agent": "Mozilla/5.0"})
            urllib.request.urlopen(req, timeout=20, context=ctx).read()
            print(int(time.time()), round(time.time() - t, 3), flush=True)
        except Exception:
            print(int(time.time()), "fail", flush=True)
EOF
# Download hog: 4 threads streaming 1 GB test files (OVH, Hetzner). One process.
# Cloudflare's speed test rate-limits (429) after a few runs, so it isn't used here.
cat > "$TMP/hog.py" <<'EOF'
import threading, urllib.request, ssl
ctx = ssl.create_default_context(cafile="/etc/ssl/cert.pem")
def pull(url):
    while True:
        try:
            r = urllib.request.urlopen(url, timeout=30, context=ctx)
            while r.read(1 << 20): pass
        except Exception: pass
for u in ["https://proof.ovh.net/files/1Gb.dat", "https://ash-speed.hetzner.com/1GB.bin"] * 2:
    threading.Thread(target=pull, args=(u,), daemon=True).start()
threading.Event().wait()
EOF

P=15   # seconds per phase
python3 -u "$TMP/loader.py" $((P*4)) pageloader > "$TMP/loads" & L=$!; PIDS+=($L)
T0=$(date +%s); sleep $P
python3 "$TMP/hog.py" nethog & H=$!; PIDS+=($H); T1=$(date +%s); sleep $P
bash "$S/focus.sh" start pageloader >/dev/null; T2=$(date +%s); sleep $P
bash "$S/focus.sh" stop >/dev/null; T3=$(date +%s)
wait $L; kill $H 2>/dev/null; T4=$(date +%s)

# median page load (seconds) and failures for loads that finished inside (from, to), 1s margin
phase() { awk -v a=$1 -v b=$2 '$1>a+1 && $1<b-1' "$TMP/loads" > "$TMP/p"
  med=$(grep -v fail "$TMP/p" | awk '{print $2}' | sort -n | awk '{v[NR]=$1} END{if(NR) printf "%.2f", v[int((NR+1)/2)]; else print "-"}')
  printf "  %-26s median %5s s   (%d loads, %d failed)\n" "$3" "$med" "$(wc -l < "$TMP/p")" "$(grep -c fail "$TMP/p")"; }
phase $T0 $T1 "quiet network"
phase $T1 $T2 "download running"
phase $T2 $T3 "download + focus mode"
phase $T3 $T4 "download, focus off again"
