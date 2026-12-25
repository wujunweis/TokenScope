package main

import (
	"bytes"
	"math"
	"strings"
	"testing"
	"time"
)

func TestEstimatedValuesAndUnknownUsage(t *testing.T) {
	now := time.Unix(1735725600, 0).UTC()
	usage := counts{1000000, 100000, 900000}
	rows := []sample{
		{App: "A", Model: "gpt-6.3-astra", At: now.Unix(), counts: usage},
		{App: "A", Model: "openai/gpt-6.2-sol", At: now.Unix(), counts: usage},
		{App: "A", Model: "Unspecified", At: now.Unix(), counts: counts{Input: 50}},
		{App: "B", Model: "unknown", counts: counts{Output: 9}},
		{App: "C", Model: "gpt-5.5", At: now.Unix() + 100, counts: usage},
	}
	today := summarize(rows, now, 0)
	if math.Abs(today.ModelValues["gpt-6.3-astra"].USD-5.16) > 1e-6 || math.Abs(today.Value.USD-6.45) > 1e-6 ||
		today.Value.Priced != 2200000 || today.Value.Unpriced != 50 || today.AppValues["A"] != today.Value ||
		len(today.AppValues) != 1 || len(today.Rates) != 2 || today.Rates["openai/gpt-6.2-sol"].Output != 10 {
		t.Fatalf("incorrect estimates %+v", today)
	}
	if today.Bins[now.Hour()].Value != today.Value {
		t.Fatal("time bucket price mismatch")
	}
	all := summarize(rows, now, 3)
	if all.Value.Unpriced != 59 || all.AppValues["B"].Priced != 0 {
		t.Fatal("missing undated unpriced tokens")
	}
	var csv bytes.Buffer
	if err := exportCSV(&csv, all); err != nil || !strings.Contains(csv.String(), "6.45000000,50") || !strings.Contains(csv.String(), ",9,,9") {
		t.Fatalf("export %v %s", err, csv.String())
	}
	if _, ok := lookup("gpt-6.3-astra-private"); ok {
		t.Fatal("unexpected price for unlisted model")
	}
}

func TestCacheCreationPricing(t *testing.T) {
	reader := newReader(claude, "test")
	reader.parse([]byte(`{"type":"assistant","timestamp":"2025-04-01T08:00:00Z","message":{"model":"claude-opus-5-5","id":"msg","usage":{"input_tokens":100000,"output_tokens":10000,"cache_read_input_tokens":500000,"cache_creation_input_tokens":300000,"cache_creation":{"ephemeral_1h_input_tokens":100000,"ephemeral_5m_input_tokens":200000}}}}`))
	if len(reader.rows) != 1 {
		t.Fatal("missing Claude sample")
	}
	for _, s := range reader.rows {
		if v := estimate(s); v.Priced != 910000 || math.Abs(v.USD-2.50) > 1e-6 {
			t.Fatalf("cache write price %+v", v)
		}
	}
}
