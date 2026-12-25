package main

import (
	"encoding/csv"
	"io"
	"sort"
	"strconv"
	"strings"
	"time"
)

type bucket struct {
	Label string
	Value tokenValue
	counts
}
type report struct {
	Rates                  map[string]rate
	Total                  counts
	Value                  tokenValue
	AppValues, ModelValues map[string]tokenValue
	Apps, Models           map[string]counts
	Bins                   []bucket
	Undated                int64
	Visible                int
}
type snapshot struct {
	Reports []report
	Health  []health
	Updated string
}

func day(t time.Time) time.Time {
	return time.Date(t.Year(), t.Month(), t.Day(), 0, 0, 0, 0, t.Location())
}
func summarize(rows []sample, now time.Time, period int) report {
	r := report{AppValues: map[string]tokenValue{}, ModelValues: map[string]tokenValue{}, Apps: map[string]counts{}, Models: map[string]counts{}}
	start := day(now)
	end := start.AddDate(0, 0, 1)
	layout := "Jan 2"
	switch period {
	case 0:
		layout = "3 PM"
	case 1:
		start = start.AddDate(0, 0, -6)
	case 2:
		start = start.AddDate(0, 0, -29)
	case 3:
		layout = "Jan 06"
		for _, s := range rows {
			if s.At > 0 && s.At < start.Unix() {
				start = time.Unix(s.At, 0).In(now.Location())
			}
		}
		start = time.Date(start.Year(), start.Month(), 1, 0, 0, 0, 0, now.Location())
	}
	var times []int64
	for t := start; t.Before(end); {
		times = append(times, t.Unix())
		r.Bins = append(r.Bins, bucket{Label: t.Format(layout)})
		if !t.After(now) {
			r.Visible++
		}
		switch period {
		case 0:
			t = t.Add(time.Hour)
		case 3:
			t = t.AddDate(0, 1, 0)
		default:
			t = t.AddDate(0, 0, 1)
		}
	}
	for _, s := range rows {
		bin := -1
		if s.At == 0 {
			if period != 3 {
				continue
			}
			r.Undated += s.Input + s.Output
		} else {
			if s.At < start.Unix() || s.At > now.Unix() {
				continue
			}
			i := sort.Search(len(times), func(i int) bool { return times[i] > s.At }) - 1
			if i < 0 {
				continue
			}
			bin = i
			r.Bins[i].counts = r.Bins[i].counts.plus(s.counts)
		}
		price := estimate(s)
		if bin >= 0 {
			r.Bins[bin].Value = r.Bins[bin].Value.plus(price)
		}
		r.Value = r.Value.plus(price)
		r.AppValues[s.App] = r.AppValues[s.App].plus(price)
		r.ModelValues[s.Model] = r.ModelValues[s.Model].plus(price)
		r.Total = r.Total.plus(s.counts)
		r.Apps[s.App] = r.Apps[s.App].plus(s.counts)
		r.Models[s.Model] = r.Models[s.Model].plus(s.counts)
	}
	r.Rates = make(map[string]rate)
	for name := range r.Models {
		if v, ok := lookup(name); ok {
			r.Rates[name] = v
		}
	}
	return r
}
func build(rows []sample, coverage []health, now time.Time) *snapshot {
	s := &snapshot{Health: coverage, Updated: now.Format("15:04:05")}
	for i := 0; i < 4; i++ {
		s.Reports = append(s.Reports, summarize(rows, now, i))
	}
	return s
}
func exportCSV(out io.Writer, r report) error {
	w := csv.NewWriter(out)
	w.UseCRLF = true
	if err := w.Write([]string{"application", "input_including_cache", "output", "cached_subset", "total", "estimated_usd", "unpriced_tokens"}); err != nil {
		return err
	}
	names := make([]string, 0, len(r.Apps))
	for k := range r.Apps {
		names = append(names, k)
	}
	sort.Strings(names)
	for _, name := range names {
		c := r.Apps[name]
		price := r.AppValues[name]
		if len(name) > 0 && strings.ContainsAny(name[:1], "=+-@") {
			name = "'" + name
		}
		line := []string{name}
		for _, n := range []int64{c.Input, c.Output, c.Cached, c.Input + c.Output} {
			line = append(line, strconv.FormatInt(n, 10))
		}
		usd := ""
		if price.Priced > 0 {
			usd = strconv.FormatFloat(price.USD, 'f', 8, 64)
		}
		line = append(line, usd, strconv.FormatInt(price.Unpriced, 10))
		if err := w.Write(line); err != nil {
			return err
		}
	}
	w.Flush()
	return w.Error()
}
