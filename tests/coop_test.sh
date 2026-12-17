cd "$(dirname "$0")/.."
G="$LOCALAPPDATA/Programs/Godot/Godot_v4.7.2-stable_win64_console.exe"
O="${TMPDIR:-/tmp}/warstrategy_coop"
mkdir -p "$O"
p(){ n=$1; shift; timeout 150 "$G" --headless --path . -- --net-test addr="${ADDR:-127.0.0.1}" "$@" > "$O/$n.log" 2>&1; }
p A role=host name=A mode=coop &
sleep 0.5
p B role=join name=B side=1 mode=coop &
wait
grep -h "^NET" "$O"/A.log
grep -h "^NET" "$O"/B.log
grep -hiE "SCRIPT ERROR|^ERROR" -A2 "$O"/*.log | head -20
