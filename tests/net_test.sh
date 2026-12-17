cd "$(dirname "$0")/.."
G="$LOCALAPPDATA/Programs/Godot/Godot_v4.7.2-stable_win64_console.exe"
O="${TMPDIR:-/tmp}/warstrategy_net"
mkdir -p "$O"
p(){ n=$1; shift; timeout 150 "$G" --headless --path . -- --net-test addr="${ADDR:-127.0.0.1}" "$@" > "$O/$n.log" 2>&1; }
p A role=host name=A side=0 verdict_at=45 &
sleep 0.5
p B role=join name=B side=0 &
p C role=join name=C side=1 &
p D role=join name=D side=1 quit_at=8 &
p E role=join name=E side=1 join_at=32 &
wait
grep -h "^NET" "$O"/A.log
for n in B C D E; do grep -h "^NET" "$O/$n.log" | grep -v "(from)" | head -8; done
grep -hiE "SCRIPT ERROR|at: " "$O"/*.log | sort | uniq -c | head -20
