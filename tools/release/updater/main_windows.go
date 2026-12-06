package main

import (
	"context"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"time"
	"unsafe"
)

const processRights = 0x100000 | 0x1000 // SYNCHRONIZE + QUERY_LIMITED_INFORMATION
const reparseAttribute = 0x400

var kernel = syscall.NewLazyDLL("kernel32.dll")
var queryImage = kernel.NewProc("QueryFullProcessImageNameW")
var user32 = syscall.NewLazyDLL("user32.dll")
var messageBox = user32.NewProc("MessageBoxW")

func validatedDirectory(path string) error {
	if !filepath.IsAbs(path) || len(filepath.VolumeName(path)) != 2 {
		return errors.New("updates require a local installation")
	}
	for p := filepath.Clean(path); ; p = filepath.Dir(p) {
		w, err := syscall.UTF16PtrFromString(p)
		if err != nil {
			return err
		}
		attributes, err := syscall.GetFileAttributes(w)
		if err != nil {
			return err
		}
		if attributes&reparseAttribute != 0 || attributes&syscall.FILE_ATTRIBUTE_DIRECTORY == 0 {
			return errors.New("cannot update through a redirected directory")
		}
		if next := filepath.Dir(p); next == p {
			break
		}
	}
	return nil
}

func runningGame(pid uint32, expected string) (syscall.Handle, error) {
	handle, err := syscall.OpenProcess(processRights, false, pid)
	if err != nil {
		return 0, err
	}
	buffer := make([]uint16, 32768)
	n := uint32(len(buffer))
	ok, _, callErr := queryImage.Call(uintptr(handle), 0,
		uintptr(unsafe.Pointer(&buffer[0])), uintptr(unsafe.Pointer(&n)))
	if ok == 0 || n > uint32(len(buffer)) {
		_ = syscall.CloseHandle(handle)
		return 0, callErr
	}
	if !strings.EqualFold(filepath.Clean(syscall.UTF16ToString(buffer[:n])), expected) {
		_ = syscall.CloseHandle(handle)
		return 0, errors.New("update caller is not this Black Day executable")
	}
	return handle, nil
}

func fileOK(path string) error {
	info, err := os.Lstat(path)
	if err != nil {
		return err
	}
	if !info.Mode().IsRegular() {
		return errors.New("unexpected installation file type")
	}
	w, err := syscall.UTF16PtrFromString(path)
	if err != nil {
		return err
	}
	attr, err := syscall.GetFileAttributes(w)
	if err != nil {
		return err
	}
	if attr&reparseAttribute != 0 {
		return errors.New("refusing a redirected installation file")
	}
	return nil
}

func showFailure() {
	msg, _ := syscall.UTF16PtrFromString("The update could not be applied. Launch Black Day again. / Не удалось установить обновление. Запусти Black Day снова.")
	title, _ := syscall.UTF16PtrFromString("Black Day")
	_, _, _ = messageBox.Call(0, uintptr(unsafe.Pointer(msg)), uintptr(unsafe.Pointer(title)), 0x10)
}

func main() {
	if len(os.Args) != 5 {
		return
	}
	// The game launches a fresh copy of this helper, whose directory holds only update files.
	self, err := os.Executable()
	if err != nil {
		return
	}
	stage := filepath.Dir(self)
	if !strings.HasPrefix(filepath.Base(stage), "update-") || validatedDirectory(stage) != nil ||
		!strings.EqualFold(filepath.Base(self), helperName) {
		return
	}
	exe, version := filepath.Clean(os.Args[1]), os.Args[2]
	pid, err := strconv.ParseUint(os.Args[3], 10, 32)
	if err != nil || os.Args[4] != "windows-x64" {
		return
	}
	if _, err := os.Stat(filepath.Join(stage, "ready.txt")); !os.IsNotExist(err) {
		return
	}
	closed, err := applyRelease(stage, exe, version, uint32(pid))
	if err != nil {
		_ = atomicStatus(stage, "failed", err.Error())
		if closed {
			showFailure()
		}
	} else if closed {
		_ = atomicStatus(stage, "installed", "")
	}
}

func applyRelease(stage, exe, version string, pid uint32) (bool, error) {
	install := filepath.Dir(exe)
	if !strings.EqualFold(filepath.Base(exe), exeName) || filepath.Clean(install) == stage {
		return false, errors.New("unsupported game executable")
	}
	if err := validatedDirectory(install); err != nil {
		return false, err
	}
	for _, name := range files {
		if err := fileOK(filepath.Join(install, name)); err != nil {
			return false, err
		}
	}
	handle, err := runningGame(pid, exe)
	if err != nil {
		return false, err
	}
	defer syscall.CloseHandle(handle)

	client := trustedClient()
	active, stop := context.WithCancel(context.Background())
	defer stop()
	go observeCancel(active, stop, stage)
	ctx, cancel := context.WithTimeout(active, 20*time.Second)
	m, state, err := chooseRelease(ctx, client, channelURL, version)
	cancel()
	if err != nil {
		return false, err
	}
	if state != "downloading" {
		return false, atomicStatus(stage, state, m.Version)
	}
	if err := atomicStatus(stage, "downloading", m.Version); err != nil {
		return false, err
	}
	archive := filepath.Join(stage, "release.zip")
	ctx, cancel = context.WithTimeout(active, downloadTimeout)
	err = download(ctx, client, assetURL(m.Version), archive, m)
	cancel()
	if err != nil {
		return false, err
	}
	defer os.Remove(archive)

	incoming, err := os.MkdirTemp(install, ".blackday-incoming-")
	if err != nil {
		return false, err
	}
	defer cleanKnown(incoming)
	if err := unpack(archive, incoming); err != nil {
		return false, err
	}
	if err := smokeRelease(active, incoming, m.Version); err != nil {
		return false, err
	}
	if active.Err() != nil {
		return false, active.Err()
	}
	if err := atomicStatus(stage, "ready", m.Version); err != nil {
		return false, err
	}
	result, err := syscall.WaitForSingleObject(handle, 60000)
	if err != nil || result != 0 {
		return false, errors.New("the game did not close in time")
	}
	if active.Err() != nil {
		return false, active.Err()
	}
	if err := swapAndRestart(install, incoming); err != nil {
		return true, err
	}
	return true, nil
}

func cleanKnown(dir string) {
	for _, name := range files {
		_ = os.Remove(filepath.Join(dir, name))
	}
	_ = os.Remove(dir)
}

func swapAndRestart(install, incoming string) error {
	backup, err := os.MkdirTemp(install, ".blackday-rollback-")
	if err != nil {
		return err
	}
	safeCleanup := true
	defer func() {
		if safeCleanup {
			cleanKnown(backup)
		}
	}()
	var oldMoved, newMoved []string
	restore := func(initial error) error {
		var problems []error
		for i := len(newMoved) - 1; i >= 0; i-- {
			name := newMoved[i]
			if err := os.Rename(filepath.Join(install, name), filepath.Join(incoming, name)); err != nil {
				problems = append(problems, err)
			}
		}
		for i := len(oldMoved) - 1; i >= 0; i-- {
			name := oldMoved[i]
			if err := os.Rename(filepath.Join(backup, name), filepath.Join(install, name)); err != nil {
				problems = append(problems, err)
			}
		}
		if len(problems) > 0 {
			safeCleanup = false
			return fmt.Errorf("%w; restore directory preserved at %s: %v", initial, backup, problems)
		}
		return initial
	}
	for _, name := range files {
		old := filepath.Join(install, name)
		if err := fileOK(old); err != nil {
			return restore(err)
		}
		if err := os.Rename(old, filepath.Join(backup, name)); err != nil {
			return restore(err)
		}
		oldMoved = append(oldMoved, name)
	}
	for _, name := range files {
		if err := os.Rename(filepath.Join(incoming, name), filepath.Join(install, name)); err != nil {
			return restore(err)
		}
		newMoved = append(newMoved, name)
	}
	cmd := exec.Command(filepath.Join(install, exeName))
	cmd.Dir = install
	if err := cmd.Start(); err != nil {
		return restore(err)
	}
	_ = cmd.Process.Release()
	return nil
}

func observeCancel(ctx context.Context, stop context.CancelFunc, stage string) {
	ticker := time.NewTicker(200 * time.Millisecond)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			if _, err := os.Stat(filepath.Join(stage, "cancel.txt")); err == nil {
				stop()
				return
			}
		}
	}
}

func smokeRelease(parent context.Context, incoming, version string) error {
	isolated, err := os.MkdirTemp(incoming, ".blackday-smoke-")
	if err != nil {
		return err
	}
	// This is our freshly created subdirectory, not the player's AppData.
	defer func() {
		if filepath.Dir(isolated) == incoming && validatedDirectory(isolated) == nil {
			_ = os.RemoveAll(isolated)
		}
	}()
	ctx, cancel := context.WithTimeout(parent, 60*time.Second)
	defer cancel()
	logPath := filepath.Join(isolated, "boot.log")
	cmd := exec.CommandContext(ctx, filepath.Join(incoming, exeName), "--headless", "--quit-after", "90", "--log-file", logPath)
	cmd.Dir = incoming
	cmd.Env = append(os.Environ(), "APPDATA="+isolated, "LOCALAPPDATA="+isolated)
	cmd.SysProcAttr = &syscall.SysProcAttr{HideWindow: true}
	if err := cmd.Run(); err != nil {
		return fmt.Errorf("the new build failed its startup check: %w", err)
	}
	data, err := os.ReadFile(logPath)
	if err != nil {
		return err
	}
	log := string(data)
	if !strings.Contains(log, "Black Day "+version+" |") ||
		!strings.Contains(log, filepath.Base(isolated)) ||
		strings.Contains(log, "SCRIPT ERROR") || strings.Contains(log, "ERROR:") {
		return errors.New("the new build did not pass its startup check")
	}
	return nil
}
