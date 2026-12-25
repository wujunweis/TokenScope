package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"strconv"
	"strings"
	"time"
)

type counts struct{ Input, Output, Cached int64 }

func (a counts) plus(b counts) counts {
	return counts{a.Input + b.Input, a.Output + b.Output, a.Cached + b.Cached}
}

type sample struct {
	ID, App, Model string
	At             int64
	writes         cacheWrites
	counts
}
type object = map[string]any

func obj(x any) object { v, _ := x.(object); return v }
func str(x any) string { v, _ := x.(string); return v }
func num(x any) int64 {
	var n int64
	switch v := x.(type) {
	case float64:
		n = int64(v)
	case int64:
		n = v
	case int:
		n = int64(v)
	case string:
		n, _ = strconv.ParseInt(v, 10, 64)
	}
	if n < 0 || n > 1_000_000_000_000 {
		return 0
	}
	return n
}
func stamp(x any) int64 {
	if s, ok := x.(string); ok {
		if d, err := time.Parse(time.RFC3339Nano, s); err == nil {
			return d.Unix()
		}
		if d, err := time.Parse("2006-01-02 15:04:05", s); err == nil {
			return d.Unix()
		}
		x, _ = strconv.ParseInt(s, 10, 64)
	}
	var v int64
	switch n := x.(type) {
	case int64:
		v = n
	case float64:
		v = int64(n)
	}
	if v > 100_000_000_000 {
		v /= 1000
	}
	return v
}
func label(s, fallback string) string {
	s = strings.TrimSpace(s)
	if s == "" || len(s) > 100 || strings.ContainsAny(s, "@\r\n\t\\") || strings.Contains(s, "://") || strings.HasPrefix(s, "/") || strings.HasPrefix(s, "sk-") {
		return fallback
	}
	return s
}
func hash(s string) string { sum := sha256.Sum256([]byte(s)); return hex.EncodeToString(sum[:16]) }
func tokenUsage(o object) counts {
	return counts{max(num(o["input_tokens"]), num(o["prompt_tokens"])), max(num(o["output_tokens"]), num(o["completion_tokens"])), max(num(o["cached_input_tokens"]), num(obj(o["input_tokens_details"])["cached_tokens"]), num(obj(o["prompt_tokens_details"])["cached_tokens"]))}
}

type reader struct {
	name, fileID string
	line, bad    int
	rows         map[string]sample
	modern       bool
	last         counts
	model        string
	requests     map[int]object
	logDate      int64
	pending      object
}

func newReader(name, path string) *reader {
	return &reader{name: name, fileID: hash(path), rows: map[string]sample{}, requests: map[int]object{}, pending: object{}}
}
func (r *reader) add(app, model, id string, at int64, c counts, write ...cacheWrites) {
	if c.Input+c.Output <= 0 {
		return
	}
	c.Cached = min(c.Input, c.Cached)
	if (at <= 0 && r.name != kiro) || at > time.Now().Add(24*time.Hour).Unix() {
		r.bad++
		return
	}
	if id == "" {
		id = fmt.Sprintf("%s:%d", r.fileID, r.line)
	}
	key := hash(r.name + "|" + app + "|" + id)
	s := sample{ID: key, App: app, Model: label(model, "Unspecified"), At: at, counts: c}
	if len(write) > 0 {
		s.writes = write[0]
	}
	r.rows[key] = s
}
func (r *reader) parse(line []byte) {
	r.line++
	if r.name == codebuddy || r.name == trae {
		r.log(string(line))
		return
	}
	var o object
	if err := json.Unmarshal(line, &o); err != nil {
		r.bad++
		return
	}
	at := stamp(o["timestamp"])
	switch r.name {
	case codex:
		p := obj(o["payload"])
		switch o["type"] {
		case "turn_context":
			r.model = str(p["model"])
		case "token_usage_record":
			if u := obj(p["usage"]); len(u) > 0 {
				r.modern = true
				r.add(codex, str(p["model"]), str(p["response_id"]), at, tokenUsage(u), cacheWrites{total: num(u["cache_write_input_tokens"])})
			}
		case "event_msg":
			if r.modern || p["type"] != "token_count" {
				return
			}
			info := obj(p["info"])
			total := tokenUsage(obj(info["total_token_usage"]))
			if total.Input+total.Output == 0 || total == r.last {
				return
			}
			cur := tokenUsage(obj(info["last_token_usage"]))
			if cur.Input+cur.Output == 0 && total.Input+total.Output > r.last.Input+r.last.Output {
				cur = counts{max(0, total.Input-r.last.Input), max(0, total.Output-r.last.Output), max(0, total.Cached-r.last.Cached)}
			}
			r.last = total
			r.add(codex, r.model, "", at, cur)
		}
	case claude:
		m := obj(o["message"])
		u := obj(m["usage"])
		if o["type"] != "assistant" || m["model"] == "<synthetic>" {
			return
		}
		read := num(u["cache_read_input_tokens"])
		id := str(m["id"])
		if id == "" {
			id = str(o["requestId"])
		}
		creation := obj(u["cache_creation"])
		long := num(creation["ephemeral_1h_input_tokens"])
		written := max(num(u["cache_creation_input_tokens"]), long+num(creation["ephemeral_5m_input_tokens"]))
		r.add(claude, str(m["model"]), id, at, counts{num(u["input_tokens"]) + written + read, num(u["output_tokens"]), read}, cacheWrites{written, long})
	case antigravity:
		c := tokenUsage(o)
		c.Cached = num(o["cache_read_tokens"])
		c.Input += c.Cached
		r.add(antigravity, str(o["model"]), fmt.Sprintf("%s:%d:%s", r.fileID, num(o["step_index"]), str(o["created_at"])), stamp(o["created_at"]), c)
	case more, kiro:
		r.add(r.name, str(o["model"]), "", at, counts{num(o["promptTokens"]), num(o["generatedTokens"]), 0})
	case gemini:
		messages, _ := o["messages"].([]any)
		for i, raw := range messages {
			m := obj(raw)
			if m["type"] != "gemini" {
				continue
			}
			u := obj(m["tokens"])
			output := num(u["output"]) + num(u["thoughts"])
			input := num(u["input"]) + num(u["tool"])
			if total := num(u["total"]); total > 0 {
				input = max(0, total-output)
			}
			id := str(m["id"])
			if id == "" {
				id = r.fileID + strconv.Itoa(i)
			}
			r.add(gemini, str(m["model"]), id, stamp(m["timestamp"]), counts{input, output, num(u["cached"])})
		}
	case imported:
		app := label(str(o["app"]), "")
		id := str(o["id"])
		u := obj(o["usage"])
		if len(u) == 0 {
			u = o
		}
		c := tokenUsage(u)
		if app == "" || id == "" || c.Input+c.Output == 0 {
			r.bad++
			return
		}
		r.add(app+" · Import", str(o["model"]), id, at, c, cacheWrites{total: num(u["cache_write_input_tokens"])})
	case vscode:
		r.patch(o)
	}
}

// VS Code appends updates to each request. Keep only the last reported totals.
func (r *reader) patch(o object) {
	path, _ := o["k"].([]any)
	if len(path) == 0 {
		r.requests = map[int]object{}
		requests, _ := obj(o["v"])["requests"].([]any)
		for i, v := range requests {
			r.requests[i] = obj(v)
		}
		return
	}
	if path[0] != "requests" {
		return
	}
	if len(path) == 1 {
		start := int(num(o["i"]))
		if o["i"] == nil && num(o["kind"]) == 2 {
			start = len(r.requests)
		}
		for i := range r.requests {
			if i >= start {
				delete(r.requests, i)
			}
		}
		values, _ := o["v"].([]any)
		for i, v := range values {
			r.requests[start+i] = obj(v)
		}
		return
	}
	i := int(num(path[1]))
	if len(path) == 2 {
		r.requests[i] = obj(o["v"])
		return
	}
	if len(path) == 3 {
		if r.requests[i] == nil {
			r.requests[i] = object{}
		}
		switch k := str(path[2]); k {
		case "requestId", "timestamp", "modelId", "result", "promptTokens", "completionTokens":
			r.requests[i][k] = o["v"]
		}
	}
}
func (r *reader) finish() {
	for i, v := range r.requests {
		m := obj(obj(v["result"])["metadata"])
		id := str(v["requestId"])
		if id == "" {
			id = fmt.Sprintf("%s:%d", r.fileID, i)
		}
		model := str(m["resolvedModel"])
		if model == "" {
			model = str(v["modelId"])
		}
		input, out := num(v["promptTokens"]), num(v["completionTokens"])
		if input == 0 {
			input = num(m["promptTokens"])
		}
		if out == 0 {
			out = num(m["outputTokens"])
		}
		r.add(vscode, model, id, stamp(v["timestamp"]), counts{input, out, 0})
	}
}

func (r *reader) log(s string) {
	if len(s) >= 23 {
		if d, err := time.ParseInLocation("2006-01-02 15:04:05.000", s[:23], time.Local); err == nil {
			r.logDate = d.Unix()
		}
	}
	if r.name == codebuddy {
		pre, body, ok := strings.Cut(s, ", usage: {")
		if !ok || !strings.Contains(pre, "requestId: ") {
			return
		}
		_, id, ok := strings.Cut(pre, "step: ")
		if !ok {
			_, id, _ = strings.Cut(pre, "requestId: ")
		}
		fields, _, _ := strings.Cut(body, "}")
		var u object
		if json.Unmarshal([]byte("{"+fields+"}"), &u) != nil {
			r.bad++
			return
		}
		r.add(codebuddy, "", id, r.logDate, counts{num(u["inputTokens"]), num(u["outputTokens"]), num(u["cacheTokens"])})
		return
	}
	for _, k := range []string{"prompt_tokens", "completion_tokens", "total_tokens"} {
		if _, tail, ok := strings.Cut(s, "\""+k+"\":"); ok {
			digits := strings.TrimSpace(tail)
			if end := strings.IndexFunc(digits, func(r rune) bool { return r < '0' || r > '9' }); end >= 0 {
				digits = digits[:end]
			}
			r.pending[k] = num(digits)
		}
	}
	if len(r.pending) == 3 {
		c := tokenUsage(r.pending)
		if c.Input+c.Output == num(r.pending["total_tokens"]) {
			r.add(trae, "", "", r.logDate, c)
		}
		r.pending = object{}
	}
}
