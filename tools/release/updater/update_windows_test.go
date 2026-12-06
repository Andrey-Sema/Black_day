package main

import (
	"os"
	"path/filepath"
	"testing"
)

func TestFailedRestartRestoresAllFilesAndLeavesSave(t *testing.T) {
	install, incoming := t.TempDir(), t.TempDir()
	for _, n := range files {
		if err := os.WriteFile(filepath.Join(install, n), []byte("old"+n), 0600); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(filepath.Join(incoming, n), []byte("not a Windows executable"), 0600); err != nil {
			t.Fatal(err)
		}
	}
	save := filepath.Join(install, "save.json")
	if err := os.WriteFile(save, []byte("keep"), 0600); err != nil {
		t.Fatal(err)
	}
	if err := swapAndRestart(install, incoming); err == nil {
		t.Fatal("launched invalid executable")
	}
	for _, n := range files {
		content, err := os.ReadFile(filepath.Join(install, n))
		if err != nil || string(content) != "old"+n {
			t.Fatalf("rollback did not restore %s: %v", n, err)
		}
	}
	if content, err := os.ReadFile(save); err != nil || string(content) != "keep" {
		t.Fatal("save modified")
	}
}
