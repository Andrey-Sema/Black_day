package main

import (
	"archive/zip"
	"context"
	"crypto/sha256"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestVersionsAndManifest(t *testing.T) {
	for _, tc := range []struct {
		a, b string
		want int
	}{
		{"0.26.0", "0.26.0", 0}, {"0.9.9", "0.10.0", -1}, {"1.2.3", "0.99.0", 1},
	} {
		if n, err := compareVersions(tc.a, tc.b); err != nil || n != tc.want {
			t.Fatalf("%v: %d %v", tc, n, err)
		}
	}
	if _, err := compareVersions("0.26.0-dev", "0.26.0"); err == nil {
		t.Fatal("unexpected pre-release")
	}
	s := fmt.Sprintf("{\"schema\":1,\"version\":\"0.26.0\",\"sha256\":\"%s\",\"size\":150}", strings.Repeat("0", 64))
	if _, err := decodeManifest([]byte(s)); err != nil {
		t.Fatal(err)
	}
	for _, invalid := range []string{s + "{}", strings.Replace(s, "150", "0", 1), strings.Replace(s, "0.26.0", "../bad", 1), strings.Replace(s, "150", "150,\"url\":\"https://else.invalid/\"", 1)} {
		if _, err := decodeManifest([]byte(invalid)); err == nil {
			t.Fatalf("accepted %s", invalid)
		}
	}
}

func TestDownloadValidatesContentAndLeavesNoFailedFile(t *testing.T) {
	body := "windows payload"
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { fmt.Fprint(w, body) }))
	defer server.Close()
	ctx := context.Background()
	m := manifest{Size: int64(len(body)), SHA256: fmt.Sprintf("%x", sha256.Sum256([]byte(body)))}
	out := filepath.Join(t.TempDir(), "release.zip")
	if err := download(ctx, server.Client(), server.URL, out, m); err != nil {
		t.Fatal(err)
	}
	m.SHA256 = strings.Repeat("0", 64)
	bad := filepath.Join(t.TempDir(), "bad.zip")
	if err := download(ctx, server.Client(), server.URL, bad, m); err == nil {
		t.Fatal("accepted wrong hash")
	}
	if _, err := os.Stat(bad); !os.IsNotExist(err) {
		t.Fatal("left invalid archive behind")
	}
	m.Size--
	if err := download(ctx, server.Client(), server.URL, bad, m); err == nil {
		t.Fatal("accepted wrong length")
	}
}

func writeZIP(t *testing.T, names []string) string {
	t.Helper()
	p := filepath.Join(t.TempDir(), "test.zip")
	f, err := os.Create(p)
	if err != nil {
		t.Fatal(err)
	}
	w := zip.NewWriter(f)
	for _, name := range names {
		entry, err := w.Create(name)
		if err != nil {
			t.Fatal(err)
		}
		if _, err = fmt.Fprint(entry, "MZ"+strings.Repeat("0", 4096)); err != nil {
			t.Fatal(err)
		}
	}
	if err = w.Close(); err != nil {
		t.Fatal(err)
	}
	if err = f.Close(); err != nil {
		t.Fatal(err)
	}
	return p
}

func TestUnpackOnlyThreeNamedWindowsFiles(t *testing.T) {
	if err := unpack(writeZIP(t, files), t.TempDir()); err != nil {
		t.Fatal(err)
	}
	for _, names := range [][]string{
		{exeName, dllName, "../else.exe"},
		{exeName, dllName, "BLACKDAYUPDATER.EXE"},
		{exeName, dllName, helperName, helperName},
		{exeName, helperName},
	} {
		if err := unpack(writeZIP(t, names), t.TempDir()); err == nil {
			t.Fatalf("accepted %v", names)
		}
	}
}

func TestLatestDoesNotRequestThePackage(t *testing.T) {
	calls := 0
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		calls++
		if r.URL.Path != "/windows-x64.json" {
			t.Errorf("unexpected download path %s", r.URL.Path)
		}
		fmt.Fprintf(w, "{\"schema\":1,\"version\":\"0.26.0\",\"sha256\":\"%s\",\"size\":10}", strings.Repeat("0", 64))
	}))
	defer server.Close()
	_, state, err := chooseRelease(context.Background(), server.Client(), server.URL+"/windows-x64.json", "0.26.0")
	if err != nil || state != "latest" || calls != 1 {
		t.Fatalf("state=%s requests=%d error=%v", state, calls, err)
	}
}
