package main

import (
	"bufio"
	"bytes"
	"database/sql"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"net/url"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"

	"github.com/klauspost/compress/zstd"
	_ "modernc.org/sqlite"
)

const (
	codex       = "Codex"
	claude      = "Claude Code"
	antigravity = "Antigravity"
	vscode      = "VS Code Chat"
	codebuddy   = "CodeBuddy"
	kiro        = "Kiro"
	more        = "Continue"
	gemini      = "Gemini CLI"
	opencode    = "OpenCode"
	cursor      = "Cursor"
	trae        = "Trae CN"
	imported    = "Local imports"
)

var sources = []string{codex, claude, antigravity, vscode, codebuddy, kiro, more, gemini, opencode, cursor, trae, imported}

type sourceFile struct{ name, path string }
type health struct {
	Source                          string
	Files, Records, Undated, Failed int
	Last                            int64
}
type version struct{ Size, Modified, Wal int64 }
type entry struct {
	state   version
	rows    map[string]sample
	partial bool
	readAt  time.Time
}
type index struct {
	home, roaming string
	cache         map[sourceFile]entry
}

func newIndex(home, roaming string) *index { return &index{home, roaming, map[sourceFile]entry{}} }
func (idx *index) imports() string         { return filepath.Join(idx.roaming, "TokenScope", "Imports") }
func (idx *index) discover(status map[string]*health) []sourceFile {
	var files []sourceFile
	add := func(name, path string) bool {
		info, err := os.Lstat(path)
		if err != nil {
			if !errors.Is(err, fs.ErrNotExist) {
				status[name].Failed++
			}
			return false
		}
		if !info.Mode().IsRegular() {
			return false
		}
		files = append(files, sourceFile{name, path})
		return true
	}
	walk := func(name, root string, accept func(path string) bool) {
		_ = filepath.WalkDir(root, func(path string, d fs.DirEntry, err error) error {
			if err != nil {
				if !errors.Is(err, fs.ErrNotExist) {
					status[name].Failed++
				}
				return nil
			}
			if d.Type().IsRegular() && accept(filepath.ToSlash(path)) {
				files = append(files, sourceFile{name, path})
			}
			return nil
		})
	}
	local := func(path string) string { return filepath.Join(idx.home, filepath.FromSlash(path)) }
	app := func(path string) string { return filepath.Join(idx.roaming, filepath.FromSlash(path)) }
	jsonl := func(path string) bool { return strings.HasSuffix(path, ".jsonl") }
	for _, dir := range []string{".codex/sessions", ".codex/archived_sessions"} {
		walk(codex, local(dir), func(p string) bool { return jsonl(p) || strings.HasSuffix(p, ".jsonl.zst") })
	}
	walk(claude, local(".claude/projects"), jsonl)
	walk(antigravity, local(".gemini/antigravity/brain"), func(p string) bool { return strings.HasSuffix(p, "/.system_generated/logs/transcript.jsonl") })
	walk(gemini, local(".gemini/tmp"), func(p string) bool { return strings.Contains(p, "/chats/session-") && strings.HasSuffix(p, ".json") })
	dirs, _ := os.ReadDir(app("Code/User/workspaceStorage"))
	for _, d := range dirs {
		if d.IsDir() {
			walk(vscode, app("Code/User/workspaceStorage/"+d.Name()+"/chatSessions"), jsonl)
		}
	}
	walk(vscode, app("Code/User/globalStorage/emptyWindowChatSessions"), jsonl)
	walk(codebuddy, app("CodeBuddy/logs"), func(p string) bool {
		return strings.HasPrefix(filepath.Base(p), "Tencent Cloud CodeBuddy") && strings.HasSuffix(p, ".log")
	})
	walk(trae, app("Trae CN/logs"), func(p string) bool {
		return strings.HasPrefix(filepath.Base(p), "ai_") && strings.HasSuffix(p, "_stdout.log")
	})
	for _, file := range []string{"devdata.sqlite", "tokens_generated.jsonl"} {
		add(kiro, app("Kiro/User/globalStorage/kiro.kiroagent/dev_data/"+file))
	}
	if !add(more, local(".continue/dev_data/devdata.sqlite")) {
		walk(more, local(".continue/dev_data"), func(p string) bool { return filepath.Base(p) == "tokensGenerated.jsonl" })
	}
	add(opencode, local(".local/share/opencode/opencode.db"))
	add(cursor, app("Cursor/User/globalStorage/state.vscdb"))
	walk(imported, idx.imports(), jsonl)
	return files
}

func (idx *index) scan(progress func(int, int)) ([]sample, []health) {
	states := map[string]*health{}
	for _, s := range sources {
		states[s] = &health{Source: s}
	}
	files := idx.discover(states)
	current := map[sourceFile]entry{}
	unique := map[string]sample{}
	var dated = map[string]int{}
	var pending []sample
	key := func(s sample) string { return fmt.Sprintf("%s|%d|%d", s.Model, s.Input, s.Output) }
	for i, file := range files {
		if progress != nil {
			progress(i, len(files))
		}
		h := states[file.name]
		h.Files++
		info, err := os.Stat(file.path)
		if err != nil {
			h.Failed++
			continue
		}
		v := version{Size: info.Size(), Modified: info.ModTime().UnixNano()}
		if isDB(file.path) {
			if wal, err := os.Stat(file.path + "-wal"); err == nil {
				v.Wal = wal.ModTime().UnixNano()
			}
		}
		prev, ok := idx.cache[file]
		if !ok || prev.state != v && (file.name != cursor || time.Since(prev.readAt) >= 5*time.Minute) {
			r := newReader(file.name, file.path)
			if err := r.read(file.path); err != nil {
				h.Failed++
				if !ok {
					continue
				}
			} else {
				prev = entry{v, r.rows, r.bad > 0, time.Now()}
			}
		}
		current[file] = prev
		if prev.partial {
			h.Failed++
		}
		for _, s := range prev.rows {
			if file.name == kiro {
				if s.At == 0 {
					pending = append(pending, s)
					continue
				}
				dated[key(s)]++
			}
			old, seen := unique[s.ID]
			if !seen {
				h.Records++
			}
			if !seen || old.Input+old.Output < s.Input+s.Output {
				unique[s.ID] = s
				h.Last = max(h.Last, s.At)
			}
		}
	}
	idx.cache = current
	for _, s := range pending {
		if k := key(s); dated[k] > 0 {
			dated[k]--
			continue
		}
		unique[s.ID] = s
		states[kiro].Undated++
		states[kiro].Records++
	}
	rows := make([]sample, 0, len(unique))
	for _, s := range unique {
		rows = append(rows, s)
	}
	sort.Slice(rows, func(i, j int) bool { return rows[i].At < rows[j].At })
	var coverage []health
	for _, name := range sources {
		coverage = append(coverage, *states[name])
	}
	return rows, coverage
}

func isDB(path string) bool {
	switch filepath.Ext(path) {
	case ".sqlite", ".vscdb", ".db":
		return true
	}
	return false
}
func (r *reader) read(path string) error {
	if isDB(path) {
		return r.readDB(path)
	}
	f, err := os.Open(path)
	if err != nil {
		return err
	}
	defer f.Close()
	var input io.Reader = f
	if strings.HasSuffix(path, ".zst") {
		decoder, err := zstd.NewReader(f, zstd.WithDecoderConcurrency(1), zstd.WithDecoderMaxMemory(256<<20))
		if err != nil {
			return err
		}
		defer decoder.Close()
		input = decoder
	}
	if r.name == gemini {
		b, err := io.ReadAll(io.LimitReader(input, 64<<20))
		if err != nil {
			return err
		}
		r.parse(b)
		return nil
	}
	scan := bufio.NewScanner(input)
	scan.Buffer(make([]byte, 64<<10), 64<<20)
	for scan.Scan() {
		b := scan.Bytes()
		if len(b) == 0 {
			continue
		}
		if r.name == codex {
			prefix := b[:min(240, len(b))]
			if !bytes.Contains(prefix, []byte("token_usage_record")) && !bytes.Contains(prefix, []byte("token_count")) && !bytes.Contains(prefix, []byte("turn_context")) {
				continue
			}
		}
		if r.name == claude && !bytes.Contains(b, []byte("\"usage\"")) {
			continue
		}
		if r.name == codebuddy && !bytes.Contains(b, []byte(", usage: {")) {
			continue
		}
		r.parse(b)
	}
	r.finish()
	return scan.Err()
}

func (r *reader) readDB(path string) error {
	file := filepath.ToSlash(path)
	if !strings.HasPrefix(file, "/") {
		file = "/" + file
	}
	addr := url.URL{Scheme: "file", Path: file, RawQuery: "mode=ro&_pragma=busy_timeout(500)"}
	db, err := sql.Open("sqlite", addr.String())
	if err != nil {
		return err
	}
	defer db.Close()
	query := "SELECT id,strftime('%Y-%m-%dT%H:%M:%SZ',timestamp),model,tokens_prompt,tokens_generated,0,0 FROM tokens_generated"
	switch r.name {
	case cursor:
		query = `SELECT key, json_extract(value,'$.createdAt'),json_extract(value,'$.modelInfo.modelName'),
    json_extract(value,'$.tokenCount.inputTokens'),json_extract(value,'$.tokenCount.outputTokens'),0,0
    FROM cursorDiskKV WHERE key GLOB 'bubbleId:*' AND json_valid(value)
    AND (json_extract(value,'$.tokenCount.inputTokens')>0 OR json_extract(value,'$.tokenCount.outputTokens')>0)`
	case opencode:
		query = `SELECT id,time_created,json_extract(data,'$.modelID'),
   coalesce(json_extract(data,'$.tokens.input'),0)+coalesce(json_extract(data,'$.tokens.cache.read'),0)+coalesce(json_extract(data,'$.tokens.cache.write'),0),
   coalesce(json_extract(data,'$.tokens.output'),0)+coalesce(json_extract(data,'$.tokens.reasoning'),0),
   json_extract(data,'$.tokens.cache.read'),json_extract(data,'$.tokens.cache.write') FROM message WHERE json_valid(data) AND json_extract(data,'$.role')='assistant'`
	}
	rows, err := db.Query(query)
	if err != nil {
		return err
	}
	defer rows.Close()
	for rows.Next() {
		var id, ts, model, in, out, read, write any
		if err = rows.Scan(&id, &ts, &model, &in, &out, &read, &write); err != nil {
			return err
		}
		r.add(r.name, str(model), fmt.Sprint(id), stamp(ts), counts{num(in), num(out), num(read)}, cacheWrites{total: num(write)})
	}
	return rows.Err()
}
