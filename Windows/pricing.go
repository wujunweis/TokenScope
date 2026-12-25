package main

import (
	_ "embed"
	"encoding/json"
	"strings"
)

//go:embed rates.json
var rateData []byte

// Standard text rates in USD per million tokens.
type rate struct {
	Models                                []string
	Input, Read, Output, Write, LongWrite float64
}

var rates = func() map[string]rate {
	var rows []rate
	if err := json.Unmarshal(rateData, &rows); err != nil {
		panic(err)
	}
	byName := map[string]rate{}
	for _, r := range rows {
		if r.Write == 0 {
			r.Write = r.Input
		}
		if r.LongWrite == 0 {
			r.LongWrite = r.Input
		}
		for _, m := range r.Models {
			byName[m] = r
		}
	}
	return byName
}()

type cacheWrites struct{ total, long int64 }
type tokenValue struct {
	USD              float64
	Priced, Unpriced int64
}

func lookup(model string) (rate, bool) {
	id := strings.ToLower(model)
	if strings.HasPrefix(id, "openai/gpt-") || strings.HasPrefix(id, "anthropic/claude-") {
		_, id, _ = strings.Cut(id, "/")
	}
	r, ok := rates[id]
	return r, ok
}

func estimate(s sample) tokenValue {
	r, ok := lookup(s.Model)
	if !ok {
		return tokenValue{Unpriced: s.Input + s.Output}
	}
	fresh := s.Input - s.Cached
	written := min(fresh, max(0, s.writes.total))
	long := min(written, max(0, s.writes.long))
	base := float64(fresh-written)*r.Input + float64(s.Cached)*r.Read
	storage := float64(written-long)*r.Write + float64(long)*r.LongWrite
	return tokenValue{Priced: s.Input + s.Output, USD: (base + storage + float64(s.Output)*r.Output) / 1e6}
}
func (v tokenValue) plus(b tokenValue) tokenValue {
	return tokenValue{v.USD + b.USD, v.Priced + b.Priced, v.Unpriced + b.Unpriced}
}
