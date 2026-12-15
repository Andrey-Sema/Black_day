import hashlib, json, os, shutil, sys
from pathlib import Path
build, out = Path(sys.argv[1]), Path(sys.argv[2])
out.mkdir(parents=True, exist_ok=True)
names = ("BlackDay.exe", "libblackday.windows.template_release.x86_64.dll")
for name in names:
    source = build / name
    assert source.stat().st_size > 0
    shutil.copyfile(source, out / name)
(out / "Play-Cpp.cmd").write_bytes("@echo off\r\ncd /d \"%~dp0\"\r\nstart \"\" \"%~dp0BlackDay.exe\" -- --experimental-native-assault --experimental-native-defense\r\n".encode("ascii"))
(out / "Play-Regular.cmd").write_bytes("@echo off\r\ncd /d \"%~dp0\"\r\nstart \"\" \"%~dp0BlackDay.exe\"\r\n".encode("ascii"))
(out / "README.txt").write_text("Black Day 0.26.3 — Windows x64 C++ playtest\n\nРаспакуй весь архив в отдельную папку и запусти Play-Cpp.cmd. Этот запуск запрашивает C++ для штурма и обороны. Если конкретная карта или состояние не поддерживается, игра использует GDScript. Смотри F9 → performance.simulation → mode, cpp_ticks и cpp_core_reason. Простой запуск BlackDay.exe или Play-Regular.cmd оставляет обычный режим; отдельные нативные модули в нём могут работать.\n\nТестовая сборка хранит данные отдельно под именем Black Day CPP Playtest, не стирает обычные профили и не содержит автообновлятора. Не перемещай EXE отдельно от DLL. Не является публичным релизом. Windows CI проверяет запуск и маршрутизацию, не измеряет FPS на твоём компьютере.\n", encoding="utf-8-sig")
sha = {name: hashlib.file_digest((out / name).open("rb"), "sha256").hexdigest() for name in names}
(out / "BUILD.json").write_text(json.dumps({"version": "0.26.3", "kind": "private-cpp-playtest", "commit": os.environ["GITHUB_SHA"], "sha256": sha}, indent=2)+"\n", encoding="utf-8")
assert not (out / "BlackDayUpdater.exe").exists()
