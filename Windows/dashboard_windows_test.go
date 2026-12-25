//go:build windows

package main

import (
	"encoding/json"
	"os"
	"path/filepath"
	"runtime"
	"syscall"
	"testing"
	"time"

	"golang.org/x/sys/windows"
)

// Exercise the same WebView2 window and native-to-JavaScript bridge as the app.
// No user data directories are scanned during this test.
func TestWindowsDashboard(t *testing.T) {
	runtime.LockOSThread()
	defer runtime.UnlockOSThread()
	if err := windows.CoInitializeEx(0, windows.COINIT_APARTMENTTHREADED); err != nil && err != syscall.Errno(1) {
		t.Fatal(err)
	}
	defer windows.CoUninitialize()
	dir, err := os.UserCacheDir()
	if err != nil {
		t.Fatal(err)
	}
	view, err := createDashboard(filepath.Join(dir, "TokenScope", "WebView2Test"))
	if err != nil {
		t.Fatal(err)
	}
	defer view.Destroy()
	if windowIcon(uintptr(view.Window())) == 0 {
		t.Fatal("missing window and notification area icon")
	}
	now := time.Now()
	rows := []sample{{App: "Example", Model: "gpt-6.3-astra", At: now.Unix(), counts: counts{90000, 73, 50000}}}
	payload, err := json.Marshal(build(rows, []health{{Source: "Example", Records: 1}}, now))
	if err != nil {
		t.Fatal(err)
	}
	result := "timed out waiting for dashboard"
	if err := view.Bind("dashboardResult", func(value string) { result = value; view.Dispatch(view.Terminate) }); err != nil {
		t.Fatal(err)
	}
	if err := view.Bind("refreshUsage", func() {
		view.Dispatch(func() {
			view.Eval(`(()=>{
   try {
    window.renderUsage(` + string(payload) + `);
    const byId=id=>document.getElementById(id);
    if(byId('graph').querySelectorAll('.series').length!==4)throw Error('Default comparison');
    byId('line').click();
    if(!byId('graph').querySelector('svg path')||byId('graph').clientWidth<100)throw Error('Missing line chart');
    const bounds=id=>byId(id).getBoundingClientRect();
    const peakFits=()=>bounds('peak').left>=bounds('graph').left && bounds('peak').right<=bounds('graph').right;
    if(!peakFits()||!byId('ranking').querySelector('.app svg'))throw Error('Missing or clipped chart details');
    if(byId('ranking').querySelector('.row .usd')?.textContent!=='$0.34'||byId('ranking').querySelectorAll('.track i').length!==3)throw Error('Token value or breakdown');
    byId('metrics').children[2].click();
    byId('bars').click();
    if(byId('graph').querySelectorAll('rect').length!==7||byId('metric').textContent!=='Output'||!byId('peak').textContent.includes('73'))throw Error('Output bars');
    byId('period').children[2].click();
    if(byId('graph').querySelectorAll('rect').length!==30)throw Error('30 day range');
    if(!peakFits())throw Error('Peak spills outside chart on last day');
    byId('graph').dispatchEvent(new KeyboardEvent('keydown',{key:'ArrowLeft'}));
    if(byId('tooltip')?.querySelectorAll('.tag').length!==4)throw Error('Missing keyboard detail');
    byId('graph').dispatchEvent(new KeyboardEvent('keydown',{key:'Escape'}));
    if(!byId('peak'))throw Error('Peak did not return');
    byId('compare').click();
    if(byId('graph').querySelectorAll('.series').length!==4)throw Error('Comparison series');
    const g=bounds('graph');
    byId('graph').dispatchEvent(new PointerEvent('pointermove',{clientX:g.right-14,clientY:g.top+80}));
    if(byId('tooltip')?.querySelector('.usd')?.textContent!=='$0.34'||byId('tooltip').querySelectorAll('.tag').length!==4)throw Error('Hover details');
    byId('line').click();
    byId('sources').click();
    if(!byId('coverage').textContent.includes('Measured'))throw Error('Coverage');
    window.dashboardResult('ok');
   }catch(e){window.dashboardResult(String(e))}
  })()`)
		})
	}); err != nil {
		t.Fatal(err)
	}
	timer := time.AfterFunc(40*time.Second, func() { view.Dispatch(view.Terminate) })
	defer timer.Stop()
	view.SetHtml(dashboard)
	view.Run()
	if result != "ok" {
		t.Fatal(result)
	}
}
