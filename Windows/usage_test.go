package main

import (
	"bytes"
	"database/sql"
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/klauspost/compress/zstd"
)

func fixture(t *testing.T, root, path string, data []byte) string {
	t.Helper()
	file := filepath.Join(root, filepath.FromSlash(path))
	if err := os.MkdirAll(filepath.Dir(file), 0700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(file, data, 0600); err != nil {
		t.Fatal(err)
	}
	return file
}

func TestSessionsAndArchive(t *testing.T) {
	home := t.TempDir()
	idx := newIndex(home, filepath.Join(home, "Roaming"))
	const record = `{"type":"token_usage_record","timestamp":"2025-01-01T10:00:00Z","payload":{"response_id":"test","model":"sample","usage":{"input_tokens":600,"output_tokens":60,"cached_input_tokens":450}}}`
	const shadow = `{"type":"event_msg","timestamp":"2025-01-01T10:00:00Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":600,"output_tokens":60}}}}`
	log := []byte(record + "\n" + shadow + "\n")
	fixture(t, home, ".codex/sessions/one.jsonl", log)
	enc, err := zstd.NewWriter(nil)
	if err != nil {
		t.Fatal(err)
	}
	fixture(t, home, ".codex/archived_sessions/copy.jsonl.zst", enc.EncodeAll(log, nil))
	enc.Close()
	const message = `{"type":"assistant","timestamp":"2025-01-01T10:00:00Z","message":{"id":"two","usage":{"input_tokens":40,"cache_creation_input_tokens":60,"cache_read_input_tokens":120,"output_tokens":30}}}`
	fixture(t, home, ".claude/projects/demo/two.jsonl", []byte(message+"\n"+message))
	for i := 0; i < 2; i++ {
		rows, states := idx.scan(nil)
		if len(rows) != 2 || states[0].Files != 2 || states[0].Records != 1 || states[0].Failed != 0 {
			t.Fatalf("rows %v, status %v", rows, states)
		}
		r := summarize(rows, time.Date(2025, 1, 1, 11, 0, 0, 0, time.UTC), 0)
		if r.Apps[claude] != (counts{220, 30, 120}) || r.Total != (counts{820, 90, 570}) {
			t.Fatalf("%+v", r)
		}
	}
}

func TestDatabaseAndMatchingUndatedRows(t *testing.T) {
	home := t.TempDir()
	idx := newIndex(home, filepath.Join(home, "Roaming"))
	dir := "Kiro/User/globalStorage/kiro.kiroagent/dev_data/"
	dbFile := fixture(t, idx.roaming, dir+"devdata.sqlite", nil)
	db, err := sql.Open("sqlite", dbFile)
	if err != nil {
		t.Fatal(err)
	}
	_, err = db.Exec(`CREATE TABLE tokens_generated(id INTEGER,timestamp TEXT,model TEXT,tokens_prompt INTEGER,tokens_generated INTEGER);
 INSERT INTO tokens_generated VALUES (1,'2025-01-01 10:00:00','model',500,35)`)
	if err != nil {
		t.Fatal(err)
	}
	if err = db.Close(); err != nil {
		t.Fatal(err)
	}
	before, err := os.ReadFile(dbFile)
	if err != nil {
		t.Fatal(err)
	}
	const row = `{"model":"model","promptTokens":500,"generatedTokens":35}`
	fixture(t, idx.roaming, dir+"tokens_generated.jsonl", []byte(row+"\n"+row))
	rows, states := idx.scan(nil)
	if len(rows) != 2 || rows[0].At != 0 || rows[1].At != 1735725600 {
		t.Fatalf("rows %v, status %v", rows, states)
	}
	after, err := os.ReadFile(dbFile)
	if err != nil || !bytes.Equal(before, after) {
		t.Fatal("database changed")
	}
}

func TestImportRefreshAndExport(t *testing.T) {
	home := t.TempDir()
	idx := newIndex(home, filepath.Join(home, "Roaming"))
	const record = `{"app":"=demo","timestamp":"2025-01-01T10:00:00Z","id":"one","input_tokens":50,"output_tokens":30,"cached_input_tokens":200,"prompt":"private-marker"}`
	file := fixture(t, idx.imports(), "demo.jsonl", []byte(record))
	rows, _ := idx.scan(nil)
	if len(rows) != 1 || rows[0].Cached != 50 {
		t.Fatal(rows)
	}
	fixture(t, idx.imports(), "demo.jsonl", []byte(record+"\n"+record+"\n"+strings.Replace(record, "one", "two", 1)+"\n{"))
	rows, states := idx.scan(nil)
	if len(rows) != 2 || states[len(states)-1].Failed != 1 {
		t.Fatal(rows, states)
	}
	data := build(rows, states, time.Date(2025, 1, 1, 10, 5, 0, 0, time.UTC))
	b, err := json.Marshal(data)
	if err != nil || bytes.Contains(b, []byte("private-marker")) || bytes.Contains(b, []byte("demo.jsonl")) {
		t.Fatal("unexpected display payload")
	}
	var out bytes.Buffer
	if err := exportCSV(&out, data.Reports[0]); err != nil || !strings.Contains(out.String(), "'=demo · Import,100,60,100,160,,160\r\n") {
		t.Fatal(out.String(), err)
	}
	if err := os.Remove(file); err != nil {
		t.Fatal(err)
	}
	if rows, _ := idx.scan(nil); len(rows) != 0 {
		t.Fatal("stale cache")
	}
}

func TestRequestUpdates(t *testing.T) {
	r := newReader(vscode, "test")
	for _, s := range []string{
		`{"kind":0,"v":{"requests":[{"requestId":"one","timestamp":1735725600000}]}}`,
		`{"kind":1,"k":["requests",0,"promptTokens"],"v":10}`,
		`{"kind":1,"k":["requests",0,"promptTokens"],"v":30}`,
		`{"kind":1,"k":["requests",0,"completionTokens"],"v":5}`,
	} {
		r.parse([]byte(s))
	}
	r.finish()
	if len(r.rows) != 1 {
		t.Fatal(r.rows)
	}
	for _, row := range r.rows {
		if row.counts != (counts{30, 5, 0}) || row.At != 1735725600 {
			t.Fatal(row)
		}
	}
}

func TestPeriods(t *testing.T) {
	now := time.Date(2025, 1, 1, 10, 5, 0, 0, time.UTC)
	rows := []sample{
		{At: now.Unix(), counts: counts{90000, 73, 50000}},
		{At: now.AddDate(0, 0, -1).Unix(), counts: counts{100, 10, 0}},
		{At: now.Add(time.Hour).Unix(), counts: counts{900, 300, 0}},
		{counts: counts{12, 1, 0}},
	}
	reports := build(rows, nil, now).Reports
	for i, want := range []int{24, 7, 30, 2} {
		if len(reports[i].Bins) != want {
			t.Fatal(i, reports[i])
		}
	}
	if reports[0].Visible != 11 || reports[0].Bins[10].Output != 73 || reports[0].Total.Input != 90000 || reports[1].Total.Input != 90100 || reports[3].Undated != 13 || reports[3].Total.Output != 84 {
		t.Fatal(reports)
	}
}
