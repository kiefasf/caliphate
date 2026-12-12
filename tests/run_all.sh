# all *_rules suites at once; the two slow ones in parts side by side (a battle gives the same result however many run together)
G="$LOCALAPPDATA/Programs/Godot/Godot_v4.7.2-stable_win64_console.exe"
D="$TEMP/suites_out"; rm -rf "$D"; mkdir -p "$D"
go() { ( s0=$(date +%s); CROWD_HELPERS=${4:-1} timeout 1500 "$G" --headless --path . --script res://tests/$1.gd -- $3 > "$D/$2.txt" 2>&1; echo $? > "$D/$2.rc"; echo "$2 $(( $(date +%s) - s0 )) s" >> "$D/times" ) & }
for t in tests/*_rules.gd; do
  n=$(basename $t .gd)
  case $n in
    battle_rules) go $n battle_rules@x1 --part=x1; go $n battle_rules@x30 --part=x30; go $n battle_rules@rest --part=rest ;;
    feign_rules) go $n feign_rules@a --part=a; go $n feign_rules@b --part=b; go $n feign_rules@c --part=c ;;
    combat_rules) go $n $n "" ;;
    *) go $n $n "" ;;
  esac
done
wait
# put the parts back together
x1=$(grep "^x1 : " "$D/battle_rules@x1.txt" | cut -c6-); x30=$(grep "^x30 : " "$D/battle_rules@x30.txt" | cut -c7-)
{ echo "x1  : $x1"; echo "x30 : $x30"; if [ -n "$x1" ] && [ "$x1" = "$x30" ]; then echo "PASS  same battle at x1 and x30"; else echo "FAIL  same battle at x1 and x30"; fi; cat "$D/battle_rules@rest.txt"; } > "$D/battle_rules.txt"
cat "$D"/battle_rules@*.rc | sort -n | tail -1 > "$D/battle_rules.rc"
cat "$D/feign_rules@a.txt" "$D/feign_rules@b.txt" "$D/feign_rules@c.txt" > "$D/feign_rules.txt"
cat "$D"/feign_rules@*.rc | sort -n | tail -1 > "$D/feign_rules.rc"
for t in tests/*_rules.gd; do
  n=$(basename $t .gd); out=$(cat "$D/$n.txt")
  fails=$(echo "$out" | grep -c "^FAIL")
  errs=$(echo "$out" | grep -c "SCRIPT ERROR")
  last=$(echo "$out" | grep -E "ALL PASS|FAIL" | tail -1 | cut -c1-120)
  echo "$n rc=$(cat $D/$n.rc) fails=$fails errors=$errs | $last"
  echo "$out" | grep "^FAIL\|SCRIPT ERROR" | head -5 | cut -c1-220 | sed 's/^/    /'
done
sort -k2 -n -r "$D/times" | head -6 | tr "\n" ";"; echo
