"""Prepare an isolated build from two exact checkouts. Do not run in a game checkout."""
import os
from pathlib import Path
import shutil
import subprocess
import sys

def run(*args,cwd=None):
    subprocess.run(args,check=True,cwd=cwd)

def version(root,sha):
    if subprocess.check_output(["git","rev-parse","HEAD"],cwd=root,text=True).strip()!=sha:
        raise SystemExit(f"Wrong revision in {root}, expected {sha}")
    if subprocess.check_output(["git","status","--porcelain","--untracked-files=no"],cwd=root):
        raise SystemExit(f"Tracked changes in {root}. Use a clean copy.")

if __name__=="__main__":
    if len(sys.argv)!=4:
        raise SystemExit("python setup_lab.py PATH_TO_GAME PATH_TO_GODOT_EDITOR PATH_TO_RELEASE_TEMPLATE")
    game,godot,template=map(lambda s:Path(s).resolve(),sys.argv[1:])
    version(game,"c4125464d7e6f32a7ff6eb92cde42fe8ef570d1f")
    version(game/"native/godot-cpp","c83a65144f01ad65b4fbbca76f1a4108d2fca1f2")
    if not subprocess.check_output([str(godot),"--version"],text=True).strip().startswith("4.7.2."):
        raise SystemExit("Use Godot 4.7.2")
    windows=os.name=="nt"
    plat="windows" if windows else "linux"
    name="engine.exe" if windows else "engine.x86_64"
    lib="libblackday."+plat+".template_release.x86_64."+("dll" if windows else "so")
    for d in ("core","lab","full","home"):
        if Path(d).exists():
            raise SystemExit(f"Use fresh kit directory without {d}")
    for d in ("core/bin","lab","full","home"):
        Path(d).mkdir(parents=True)
    os.environ["HOME"]=str(Path("home").resolve())
    os.environ["PYTHONUTF8"]="1"
    shutil.copytree(game/"native","core/native",ignore=shutil.ignore_patterns(".git","*.o","*.obj",".sconsign*"))
    for d in ("assets","bin","data","scenes","src","tools"):
        shutil.copytree(game/d,Path("lab")/d)
    for f in ("default_bus_layout.tres","export_presets.cfg","icon.svg","icon.svg.import","project.godot"):
        shutil.copy2(game/f,Path("lab")/f)
    for script in ("prepare.py","engine.py","integrate.py","scheduler.py"):
        run(sys.executable,script)
    run(sys.executable,"-m","SCons","-j2","platform="+plat,"target=template_release",cwd="core/native")
    shutil.copy2(Path("core/bin")/lib,Path("full")/lib)
    shutil.copy2(Path("core/bin")/lib,Path("lab/bin")/lib)
    shutil.copy2(template,Path("full")/name)
    run(str(godot),"--headless","--path","lab","--import")
    run(str(godot),"--headless","--path","lab","--export-pack","Windows" if windows else "Linux",str(Path("full/engine.pck").resolve()))
    print("Built disposable lab. Use python affinity.py --window --seconds 30 --rounds 4")
