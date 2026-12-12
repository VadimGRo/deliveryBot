#!/usr/bin/env bash
# Усі перевірки проєкту. Запуск із теки проєкту:  GODOT=/шлях/до/godot tests/run_all.sh
# Тести з кліками мишею й знімками потребують вікна: у Linux без дисплея — через xvfb-run.
set -u
cd "$(dirname "$0")/.."
G="${GODOT:-godot}"
fail=0

run() {
  local name="$1"
  shift
  local output status
  output="$("$@" 2>&1)"
  status=$?
  printf '%s\n' "$output" |
    grep -E 'RESULT|AUTOTEST done|DEMOTEST done|MAP ERROR|FPSRUN|\[FAIL\]' |
    sed 's/^/  /'
  if [ "$status" -ne 0 ]; then
    printf '  !! %s: exit %s\n' "$name" "$status"
    fail=1
  fi
}

echo "== регресійні тести"
for t in test_blocked_return test_energy test_pause test_model_change test_preview test_urgent test_restart test_garage_cfg test_jam_door test_dock; do
  run "$t" timeout 600 "$G" --headless --path . -s "tests/$t.gd"
done
tmp="$(mktemp -d)"
run test_clean_profile env HOME="$tmp" XDG_DATA_HOME="$tmp/data" timeout 300 "$G" --headless --path . -s tests/test_clean_profile.gd
rm -rf "$tmp"
# тести з вікном: кліки мишею, макет панелі, сценарій для журі зі справжнім вводом
shots="$(mktemp -d)"
win() {
  local resolution="$1"
  shift
  if [ -n "${DISPLAY:-}" ]; then
    timeout 900 "$G" --path . --resolution "$resolution" "$@"
  else
    xvfb-run -a -s "-screen 0 ${resolution}x24" \
      timeout 900 "$G" --path . --rendering-driver opengl3 --resolution "$resolution" "$@"
  fi
}
if [ -n "${DISPLAY:-}" ] || command -v xvfb-run >/dev/null; then
  run test_house_pick win 1600x900 -s tests/test_house_pick.gd
  run shot_start env SHOT="$shots/start.png" bash -c "$(declare -f win); G='$G'; win 1600x900 -s tests/shot_start.gd"
  for res in 1280x720 1920x1080; do
    run "layout $res" env SHOT="$shots/layout_$res" bash -c "$(declare -f win); G='$G'; win $res -s tests/shot_layout.gd"
  done
  run jury_scenario env SHOT="$shots/jury" bash -c "$(declare -f win); G='$G'; win 1600x900 -s tests/jury_scenario.gd"
  for res in 1600x900 1280x720; do
    run "3D $res" env SHOT="$shots/view3d_$res.png" bash -c "$(declare -f win); G='$G'; win $res -s tests/test_view3d.gd"
  done
  # той самий автотест у 3D-вигляді: результат рейсу має збігтися з 2D до цифри
  line2d="$(timeout 600 "$G" --headless --fixed-fps 60 --path . -- --autotest --seed=7 2>&1 | grep 'AUTOTEST done')"
  line3d="$(win 1600x900 --fixed-fps 60 -- --autotest --seed=7 --view=3d 2>&1 | grep 'AUTOTEST done')"
  if [ -n "$line2d" ] && [ "$line2d" = "$line3d" ]; then
    echo "  3D не впливає на симуляцію: $line3d"
  else
    printf '  !! автотест у 3D відрізняється\n  2D: %s\n  3D: %s\n' "$line2d" "$line3d"
    fail=1
  fi
  echo "  знімки: $shots"
else
  echo "  (віконні тести пропущено: потрібен дисплей або xvfb-run)"
fi

echo "== автотест і сценарій для журі"
for s in 7 42 3 1234; do run "autotest seed $s" timeout 600 "$G" --headless --fixed-fps 60 --path . -- --autotest --seed=$s; done
for s in 1 2 3; do run "demo-test seed $s" timeout 600 "$G" --headless --fixed-fps 60 --path . -- --demo-test --seed=$s; done

echo "== той самий рейс на різних FPS і швидкостях"
reference=""
for speed in 1 8; do
  for fps in 30 60 120; do
    output="$(timeout 900 "$G" --headless --fixed-fps "$fps" --path . \
      -s tests/test_fps.gd -- --seed=11 "--speed=$speed" 2>&1)"
    status=$?
    summary="$(printf '%s\n' "$output" | grep '^FPSRUN ')"
    metrics="$(printf '%s\n' "$summary" | grep -oE 'time=.*')"
    if [ "$status" -ne 0 ] || [ -z "$metrics" ]; then
      printf '  !! Збій перевірки на %s FPS, ×%s\n%s\n' "$fps" "$speed" "$output"
      fail=1
      continue
    fi

    printf '  fps=%s %s\n' "$fps" "$summary" | sed 's/FPSRUN fps=[0-9]* //'
    if [ -z "$reference" ]; then
      reference="$metrics"
    elif [ "$metrics" != "$reference" ]; then
      echo "  !! Результат рейсу змінився"
      fail=1
    fi
  done
done

echo "== відсутня / пошкоджена карта"
"$G" --headless --path . -- --map=res://data/немає.json --quit-on-error >/dev/null 2>&1; c=$?
[ $c -eq 2 ] && echo "  MAP ERROR handled (exit 2)" || { echo "  !! exit $c"; fail=1; }

[ $fail -eq 0 ] && echo "ВСЕ ПРОЙДЕНО" || echo "Є ПОМИЛКИ"
exit $fail
