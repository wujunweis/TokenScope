//go:build windows

package main

import (
	_ "embed"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"sync/atomic"
	"time"
	"unsafe"

	webview "github.com/jchv/go-webview2"
	"github.com/jchv/go-webview2/webviewloader"
	"golang.org/x/sys/windows"
)

//go:embed dashboard.html
var dashboard string

func main() {
	runtime.LockOSThread()
	if err := run(); err != nil {
		msg, _ := windows.UTF16PtrFromString(err.Error())
		title, _ := windows.UTF16PtrFromString("TokenScope")
		windows.NewLazySystemDLL("user32.dll").NewProc("MessageBoxW").Call(0, uintptr(unsafe.Pointer(msg)), uintptr(unsafe.Pointer(title)), 0x10)
		os.Exit(1)
	}
}

func run() error {
	home, err := os.UserHomeDir()
	if err != nil {
		return err
	}
	roaming, err := os.UserConfigDir()
	if err != nil {
		return err
	}
	data, err := os.UserCacheDir()
	if err != nil {
		return err
	}
	idx := newIndex(home, roaming)
	if len(os.Args) == 2 && os.Args[1] == "--report" {
		rows, health := idx.scan(nil)
		return json.NewEncoder(os.Stdout).Encode(build(rows, health, time.Now()))
	}
	view, err := createDashboard(filepath.Join(data, "TokenScope", "WebView2"))
	if err != nil {
		return err
	}
	defer view.Destroy()
	tray := createTray(uintptr(view.Window()))
	defer tray.remove()
	var latest atomic.Pointer[snapshot]
	refresh := make(chan struct{}, 1)
	done := make(chan struct{})
	defer close(done)
	request := func() {
		select {
		case refresh <- struct{}{}:
		default:
		}
	}
	if err := view.Bind("refreshUsage", request); err != nil {
		return err
	}
	if err := view.Bind("exitMonitor", func() { view.Dispatch(view.Terminate) }); err != nil {
		return err
	}
	if err := view.Bind("openImports", func() error {
		if err := os.MkdirAll(idx.imports(), 0700); err != nil {
			return err
		}
		dir, err := windows.UTF16PtrFromString(idx.imports())
		if err != nil {
			return err
		}
		return windows.ShellExecute(0, nil, dir, nil, nil, windows.SW_SHOWNORMAL)
	}); err != nil {
		return err
	}
	if err := view.Bind("exportUsage", func(i int) (string, error) {
		data := latest.Load()
		if data == nil || i < 0 || i >= len(data.Reports) {
			return "", errors.New("Select a period first.")
		}
		dir, err := windows.KnownFolderPath(windows.FOLDERID_Downloads, 0)
		if err != nil {
			return "", err
		}
		f, err := os.CreateTemp(dir, "TokenScope-*.csv")
		if err != nil {
			return "", err
		}
		writeErr := exportCSV(f, data.Reports[i])
		closeErr := f.Close()
		if writeErr != nil {
			return "", writeErr
		}
		if closeErr != nil {
			return "", closeErr
		}
		return filepath.Base(f.Name()), nil
	}); err != nil {
		return err
	}

	go func() {
		ticker := time.NewTicker(time.Minute)
		defer ticker.Stop()
		for {
			select {
			case <-done:
				return
			case <-ticker.C:
			case <-refresh:
			}
			last := time.Time{}
			rows, health := idx.scan(func(i, n int) {
				if time.Since(last) < 500*time.Millisecond {
					return
				}
				last = time.Now()
				script := fmt.Sprintf("window.indexProgress?.(%d,%d)", i, n)
				view.Dispatch(func() { view.Eval(script) })
			})
			current := build(rows, health, time.Now())
			latest.Store(current)
			payload, err := json.Marshal(current)
			if err != nil {
				continue
			}
			view.Dispatch(func() {
				today := current.Reports[0].Total
				title := "TokenScope"
				if today.Input+today.Output > 0 {
					title += fmt.Sprintf(" · %d tokens today", today.Input+today.Output)
				}
				view.SetTitle(title)
				tray.update(title)
				view.Eval("window.renderUsage?.(" + string(payload) + ")")
			})
		}
	}()
	view.SetHtml(strings.TrimSpace(dashboard))
	view.Run()
	return nil
}

func createDashboard(profile string) (webview.WebView, error) {
	if version, err := webviewloader.GetInstalledVersion(); err != nil || version == "" {
		return nil, errors.New("Install the Microsoft Edge WebView2 Runtime and reopen TokenScope.")
	}
	view := webview.NewWithOptions(webview.WebViewOptions{
		DataPath: profile, AutoFocus: true,
		WindowOptions: webview.WindowOptions{Title: "TokenScope", IconId: appIconID, Width: 1070, Height: 820, Center: true},
	})
	if view == nil {
		return nil, errors.New("Could not open the TokenScope window.")
	}
	view.SetSize(780, 570, webview.HintMin)
	return view, nil
}
