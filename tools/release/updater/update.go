package main

import (
	"archive/zip"
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"time"
)

const (
	channelURL  = "https://raw.githubusercontent.com/Andrey-Sema/Black_day/refs/heads/release/windows/windows-x64.json"
	releaseURL  = "https://github.com/Andrey-Sema/Black_day/releases/download/"
	maxPackage  = int64(900 * 1024 * 1024)
	maxManifest = int64(4096)
	exeName     = "BlackDay.exe"
	helperName  = "BlackDayUpdater.exe"
	dllName     = "libblackday.windows.template_release.x86_64.dll"
)

var files = []string{exeName, dllName, helperName}
var versionPattern = regexp.MustCompile("^(0|[1-9][0-9]{0,5})[.](0|[1-9][0-9]{0,5})[.](0|[1-9][0-9]{0,5})$")
var digestPattern = regexp.MustCompile("^[a-f0-9]{64}$")

type manifest struct {
	Schema  int
	Version string
	SHA256  string
	Size    int64
}

func compareVersions(a, b string) (int, error) {
	if !versionPattern.MatchString(a) || !versionPattern.MatchString(b) {
		return 0, errors.New("invalid release version")
	}
	av, bv := strings.Split(a, "."), strings.Split(b, ".")
	for i := range av {
		ai, _ := strconv.Atoi(av[i])
		bi, _ := strconv.Atoi(bv[i])
		if ai < bi {
			return -1, nil
		}
		if ai > bi {
			return 1, nil
		}
	}
	return 0, nil
}

func decodeManifest(data []byte) (manifest, error) {
	var m manifest
	decoder := json.NewDecoder(bytes.NewReader(data))
	decoder.DisallowUnknownFields()
	if err := decoder.Decode(&m); err != nil {
		return m, err
	}
	if decoder.Decode(new(any)) != io.EOF ||
		m.Schema != 1 || !versionPattern.MatchString(m.Version) ||
		!digestPattern.MatchString(m.SHA256) || m.Size <= 0 || m.Size > maxPackage {
		return m, errors.New("invalid Windows release manifest")
	}
	return m, nil
}

func assetURL(version string) string {
	return releaseURL + "windows-v" + version + "/BlackDay-" + version + "-Windows-x64.zip"
}

func trustedClient() *http.Client {
	return &http.Client{
		CheckRedirect: func(next *http.Request, chain []*http.Request) error {
			if len(chain) > 4 || next.URL.Scheme != "https" ||
				next.URL.User != nil || next.URL.Port() != "" {
				return errors.New("unsafe release redirect")
			}
			switch next.URL.Hostname() {
			case "github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com", "raw.githubusercontent.com":
				return nil
			default:
				return errors.New("unexpected release hosting domain")
			}
		},
	}
}

func response(ctx context.Context, client *http.Client, url string) (*http.Response, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("User-Agent", "BlackDayUpdater/1")
	req.Header.Set("Cache-Control", "no-cache")
	resp, err := client.Do(req)
	if err != nil {
		return nil, err
	}
	if resp.StatusCode != http.StatusOK {
		_ = resp.Body.Close()
		return nil, fmt.Errorf("release server returned HTTP %d", resp.StatusCode)
	}
	return resp, nil
}

func readManifest(ctx context.Context, client *http.Client, url string) (manifest, error) {
	resp, err := response(ctx, client, url)
	if err != nil {
		return manifest{}, err
	}
	defer resp.Body.Close()
	body, err := io.ReadAll(io.LimitReader(resp.Body, maxManifest+1))
	if err != nil {
		return manifest{}, err
	}
	if int64(len(body)) > maxManifest {
		return manifest{}, errors.New("release manifest too large")
	}
	return decodeManifest(body)
}

func download(ctx context.Context, client *http.Client, url, output string, m manifest) (err error) {
	resp, err := response(ctx, client, url)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if m.Size <= 0 || m.Size > maxPackage ||
		(resp.ContentLength >= 0 && resp.ContentLength != m.Size) {
		return errors.New("release length mismatch")
	}
	f, err := os.OpenFile(output, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0600)
	if err != nil {
		return err
	}
	defer func() {
		closeErr := f.Close()
		if err == nil {
			err = closeErr
		}
		if err != nil {
			_ = os.Remove(output)
		}
	}()
	hash := sha256.New()
	n, err := io.Copy(io.MultiWriter(f, hash), io.LimitReader(resp.Body, m.Size+1))
	if err != nil {
		return err
	}
	if n != m.Size || hex.EncodeToString(hash.Sum(nil)) != m.SHA256 {
		return errors.New("release checksum mismatch")
	}
	return nil
}

func unpack(archive, dir string) error {
	reader, err := zip.OpenReader(archive)
	if err != nil {
		return err
	}
	defer reader.Close()
	expected := map[string]bool{exeName: true, dllName: true, helperName: true}
	var size uint64
	for _, src := range reader.File {
		if !expected[src.Name] || !src.Mode().IsRegular() || src.UncompressedSize64 < 4096 ||
			src.UncompressedSize64 > uint64(maxPackage)-size {
			return errors.New("unexpected Windows package entries")
		}
		delete(expected, src.Name)
		size += src.UncompressedSize64
	}
	if len(expected) != 0 {
		return errors.New("Windows package is incomplete")
	}
	for _, src := range reader.File {
		stream, err := src.Open()
		if err != nil {
			return err
		}
		p := filepath.Join(dir, src.Name)
		dest, err := os.OpenFile(p, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0700)
		if err != nil {
			_ = stream.Close()
			return err
		}
		n, copyErr := io.Copy(dest, io.LimitReader(stream, int64(src.UncompressedSize64)+1))
		_ = stream.Close()
		closeErr := dest.Close()
		if copyErr != nil || closeErr != nil || n != int64(src.UncompressedSize64) {
			return errors.New("could not extract Windows package")
		}
		check, err := os.Open(p)
		if err != nil {
			return err
		}
		var header [2]byte
		_, err = io.ReadFull(check, header[:])
		_ = check.Close()
		if err != nil || string(header[:]) != "MZ" {
			return errors.New("Windows package contains a non-executable file")
		}
	}
	return nil
}

func atomicStatus(dir, state, details string) error {
	temp, err := os.CreateTemp(dir, ".status-")
	if err != nil {
		return err
	}
	defer os.Remove(temp.Name())
	if len(details) > 512 {
		details = details[:512]
	}
	_, writeErr := temp.WriteString(details)
	closeErr := temp.Close()
	if writeErr != nil {
		return writeErr
	}
	if closeErr != nil {
		return closeErr
	}
	return os.Rename(temp.Name(), filepath.Join(dir, state+".txt"))
}

const downloadTimeout = 12 * time.Minute

func chooseRelease(ctx context.Context, client *http.Client, url, current string) (manifest, string, error) {
	m, err := readManifest(ctx, client, url)
	if err != nil {
		return m, "", err
	}
	switch cmp, err := compareVersions(current, m.Version); {
	case err != nil:
		return m, "", err
	case cmp == 0:
		return m, "latest", nil
	case cmp > 0:
		return m, "ahead", nil
	default:
		return m, "downloading", nil
	}
}
