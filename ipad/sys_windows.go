package main

import "golang.org/x/sys/windows"

// realPath は Rust の std::fs::canonicalize と同じ \\?\C:\... の形にする
func realPath(p string) string {
	name, err := windows.UTF16PtrFromString(p)
	if err != nil {
		return p
	}
	h, err := windows.CreateFile(name, 0, windows.FILE_SHARE_READ|windows.FILE_SHARE_WRITE|windows.FILE_SHARE_DELETE,
		nil, windows.OPEN_EXISTING, windows.FILE_FLAG_BACKUP_SEMANTICS, 0)
	if err != nil {
		return p
	}
	defer windows.CloseHandle(h)
	buf := make([]uint16, 1024)
	n, err := windows.GetFinalPathNameByHandle(h, &buf[0], uint32(len(buf)), 0)
	if err != nil || int(n) >= len(buf) {
		return p
	}
	return windows.UTF16ToString(buf[:n])
}

func openURL(u string) {
	verb, _ := windows.UTF16PtrFromString("open")
	file, _ := windows.UTF16PtrFromString(u)
	windows.ShellExecute(0, verb, file, nil, nil, windows.SW_SHOWNORMAL)
}

func tellError(m string) {
	text, _ := windows.UTF16PtrFromString(m)
	title, _ := windows.UTF16PtrFromString("macOS 27 iPad")
	windows.MessageBox(0, text, title, windows.MB_ICONERROR)
}
