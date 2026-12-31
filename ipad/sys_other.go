//go:build !windows

package main

import (
	"os/exec"
	"path/filepath"
)

func realPath(p string) string {
	if r, err := filepath.EvalSymlinks(p); err == nil {
		return r
	}
	return p
}
func openURL(u string)   { exec.Command("xdg-open", u).Start() }
func tellError(m string) {}
