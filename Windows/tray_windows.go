//go:build windows

package main

import (
	"golang.org/x/sys/windows"
	"unsafe"
)

// Use the NOTIFYICONDATAW prefix through the tooltip (the version 1 size).
type trayIcon struct {
	size             uint32
	window           uintptr
	id, flags, event uint32
	icon             uintptr
	tip              [64]uint16
}

var (
	shellNotify = windows.NewLazySystemDLL("shell32.dll").NewProc("Shell_NotifyIconW")
	controls    = windows.NewLazySystemDLL("comctl32.dll")
	user32      = windows.NewLazySystemDLL("user32.dll")
)

func (t *trayIcon) send(message uintptr) bool {
	ok, _, _ := shellNotify.Call(message, uintptr(unsafe.Pointer(t)))
	return ok != 0
}
func (t *trayIcon) setTip(title string) {
	text, _ := windows.UTF16FromString(title)
	copy(t.tip[:], text)
}
func (t *trayIcon) update(title string) {
	if t != nil {
		t.setTip(title)
		t.send(1)
	}
}
func (t *trayIcon) remove() {
	if t != nil {
		t.send(2)
	}
}

// Borrow the small icon registered by WebView2 for the dashboard window.
func windowIcon(hwnd uintptr) uintptr {
	const smallIcon = ^uintptr(33) // GCLP_HICONSM (-34)
	icon, _, _ := user32.NewProc("GetClassLongPtrW").Call(hwnd, smallIcon)
	return icon
}

func createTray(hwnd uintptr) *trayIcon {
	const callback = 0x8000 + 10
	icon := windowIcon(hwnd)
	if icon == 0 {
		icon, _, _ = user32.NewProc("LoadIconW").Call(0, 32512)
	}
	t := &trayIcon{window: hwnd, id: 1, flags: 7, event: callback, icon: icon}
	t.size = uint32(unsafe.Sizeof(*t))
	t.setTip("TokenScope")
	if !t.send(0) {
		return nil
	}
	show := user32.NewProc("ShowWindow")
	focus := user32.NewProc("SetForegroundWindow")
	def := controls.NewProc("DefSubclassProc")
	proc := windows.NewCallback(func(window, msg, w, l, id, ref uintptr) uintptr {
		switch msg {
		case callback:
			if l == 0x202 || l == 0x205 {
				show.Call(window, 9)
				focus.Call(window)
			}
			return 0
		case 0x10: // WM_CLOSE
			if t.send(1) {
				show.Call(window, 0)
				return 0
			}
		}
		result, _, _ := def.Call(window, msg, w, l)
		return result
	})
	ok, _, _ := controls.NewProc("SetWindowSubclass").Call(hwnd, proc, 1, 0)
	if ok == 0 {
		t.remove()
		return nil
	}
	return t
}
