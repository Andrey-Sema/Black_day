@echo off
rem Builds the native kernels (docs/CPP_MODULES.md) on Windows with Visual Studio 2022:
rem bin\libblackday.windows.template_{debug,release}.x86_64.dll.
rem Run from "x64 Native Tools Command Prompt for VS 2022" (or any shell where cl.exe is on
rem PATH), with Python and SCons installed: pip install scons
rem From Linux, tools/build_native.sh windows cross-compiles the same DLLs with MinGW-w64.
setlocal
cd /d "%~dp0"
if not exist godot-cpp\SConstruct (
	git submodule update --init godot-cpp || exit /b 1
)
for %%T in (template_debug template_release) do (
	echo == windows %%T
	scons platform=windows target=%%T -j%NUMBER_OF_PROCESSORS% || exit /b 1
)
rem Visual Studio leaves import libraries and symbols next to the DLLs; Godot needs only the DLLs.
del /q ..\bin\*.lib ..\bin\*.exp ..\bin\*.pdb ..\bin\*.ilk 2>nul
dir ..\bin
