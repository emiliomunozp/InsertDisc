#ifdef _WIN32
#define UNICODE
#define _UNICODE
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <windowsx.h>
#include <shellapi.h>
#include <commdlg.h>
#include <mmsystem.h>
#include <stdlib.h>
#include <string.h>
#include "CWin32.h"

enum { ID_OPEN = 100, ID_MUTE, ID_FULL, ID_EXIT, ID_HELP };
enum { M_REFRESH = WM_APP + 1, M_TITLE, M_ERROR, M_CURSOR, M_PRINT };

static HWND win;
static HMENU menu;
static HACCEL accel;
static rp_callbacks cb;
static rp_strings st;
static CRITICAL_SECTION lock;
static uint32_t *frame; static int fw, fh, pending;
static int stageW = 640, stageH = 480, hidden, full;
static WINDOWPLACEMENT before = { sizeof before };
static volatile LONG muted;

static wchar_t *wide(const char *s) {
    int n = MultiByteToWideChar(CP_UTF8, 0, s, -1, NULL, 0);
    wchar_t *w = calloc(n + 1, sizeof *w);
    if (w) MultiByteToWideChar(CP_UTF8, 0, s, -1, w, n);
    return w;
}
static void openPath(const wchar_t *w) {
    int n = WideCharToMultiByte(CP_UTF8, 0, w, -1, NULL, 0, NULL, NULL);
    char *s = calloc(n + 1, 1);
    if (s) { WideCharToMultiByte(CP_UTF8, 0, w, -1, s, n, NULL, NULL); cb.open(s); free(s); }
}

// ---- Drawing ---------------------------------------------------------------

static RECT zone(void) {
    RECT c; GetClientRect(win, &c);
    int cw = c.right, ch = c.bottom, w = cw, h = MulDiv(cw, stageH, stageW);
    if (h > ch) { h = ch; w = MulDiv(ch, stageW, stageH); }
    RECT r = { (cw - w) / 2, (ch - h) / 2, (cw - w) / 2 + w, (ch - h) / 2 + h };
    return r;
}
static BITMAPINFO header(int w, int h) {
    BITMAPINFO b; memset(&b, 0, sizeof b);
    b.bmiHeader.biSize = sizeof b.bmiHeader; b.bmiHeader.biWidth = w; b.bmiHeader.biHeight = -h;
    b.bmiHeader.biPlanes = 1; b.bmiHeader.biBitCount = 32; b.bmiHeader.biCompression = BI_RGB;
    return b;
}
static void paint(void) {
    PAINTSTRUCT ps; HDC dc = BeginPaint(win, &ps);
    RECT c; GetClientRect(win, &c);
    HBRUSH black = GetStockObject(BLACK_BRUSH);
    EnterCriticalSection(&lock);
    if (frame) {
        RECT z = zone(), l = { 0, 0, z.left, c.bottom }, r = { z.right, 0, c.right, c.bottom }, t = { 0, 0, c.right, z.top }, b = { 0, z.bottom, c.right, c.bottom };
        FillRect(dc, &l, black); FillRect(dc, &r, black); FillRect(dc, &t, black); FillRect(dc, &b, black);
        BITMAPINFO h = header(fw, fh);
        SetStretchBltMode(dc, COLORONCOLOR);
        StretchDIBits(dc, z.left, z.top, z.right - z.left, z.bottom - z.top, 0, 0, fw, fh, frame, &h, DIB_RGB_COLORS, SRCCOPY);
    } else FillRect(dc, &c, black);
    LeaveCriticalSection(&lock);
    EndPaint(win, &ps);
}
void rp_present(const uint32_t *p, int w, int h) {
    EnterCriticalSection(&lock);
    if (!frame || w != fw || h != fh) { free(frame); frame = malloc((size_t)w * h * 4); fw = w; fh = h; }
    if (frame) memcpy(frame, p, (size_t)w * h * 4);
    int already = pending; pending = 1;
    LeaveCriticalSection(&lock);
    if (!already) PostMessageW(win, M_REFRESH, 0, 0);
}
void rp_clear(void) {
    EnterCriticalSection(&lock); free(frame); frame = NULL; LeaveCriticalSection(&lock);
    hidden = 0; InvalidateRect(win, NULL, FALSE);
}
void rp_title(const char *t) { PostMessageW(win, M_TITLE, 0, (LPARAM)wide(t)); }
void rp_error(const char *t) { PostMessageW(win, M_ERROR, 0, (LPARAM)wide(t)); }
void rp_cursor(int h) { PostMessageW(win, M_CURSOR, h, 0); }
void rp_beep(void) { MessageBeep(MB_OK); }
void rp_choose(void) { PostMessageW(win, WM_COMMAND, ID_OPEN, 0); }
void rp_close(void) { PostMessageW(win, WM_CLOSE, 0, 0); }

// ---- Printing --------------------------------------------------------------

typedef struct { int w, h; uint32_t px[1]; } page;
void rp_print(const uint32_t *p, int w, int h) {
    page *g = malloc(sizeof(page) + (size_t)w * h * 4);
    if (!g) return;
    g->w = w; g->h = h; memcpy(g->px, p, (size_t)w * h * 4);
    if (!PostMessageW(win, M_PRINT, 0, (LPARAM)g)) free(g);
}
static void print(page *g) {
    PRINTDLGW d; memset(&d, 0, sizeof d);
    d.lStructSize = sizeof d; d.hwndOwner = win; d.Flags = PD_RETURNDC | PD_NOSELECTION | PD_NOPAGENUMS | PD_USEDEVMODECOPIESANDCOLLATE;
    if (PrintDlgW(&d) && d.hDC) {
        DOCINFOW i; memset(&i, 0, sizeof i); i.cbSize = sizeof i; i.lpszDocName = L"InsertDisc";
        int W = GetDeviceCaps(d.hDC, HORZRES), H = GetDeviceCaps(d.hDC, VERTRES), w = W, h = MulDiv(W, g->h, g->w);
        if (h > H) { h = H; w = MulDiv(H, g->w, g->h); }
        if (StartDocW(d.hDC, &i) > 0) {
            BITMAPINFO b = header(g->w, g->h);
            StartPage(d.hDC); SetStretchBltMode(d.hDC, COLORONCOLOR);
            StretchDIBits(d.hDC, (W - w) / 2, 0, w, h, 0, 0, g->w, g->h, g->px, &b, DIB_RGB_COLORS, SRCCOPY);
            EndPage(d.hDC); EndDoc(d.hDC);
        }
        DeleteDC(d.hDC);
    }
    if (d.hDevMode) GlobalFree(d.hDevMode);
    if (d.hDevNames) GlobalFree(d.hDevNames);
    free(g);
}

// ---- Language --------------------------------------------------------------

int rp_languages(char *out, int size) {
    wchar_t w[256]; ULONG n = 0, len = 256;
    if (!GetUserPreferredUILanguages(MUI_LANGUAGE_NAME, &n, w, &len) || !n) return 0;
    for (ULONG i = 0; i + 2 < len; i++) if (!w[i]) w[i] = L',';   // double-null-terminated list
    return WideCharToMultiByte(CP_UTF8, 0, w, -1, out, size, NULL, NULL) > 0;
}

// ---- Text ------------------------------------------------------------------

int rp_text(const char *t, int w, int h, int size, int bold, int italic, int align, uint8_t *out) {
    uint32_t *px = NULL; BITMAPINFO b = header(w, h);
    HDC dc = CreateCompatibleDC(NULL);
    if (!dc) return 0;
    HBITMAP m = CreateDIBSection(dc, &b, DIB_RGB_COLORS, (void **)&px, NULL, 0);
    if (!m) { DeleteDC(dc); return 0; }
    HGDIOBJ om = SelectObject(dc, m);
    HFONT f = CreateFontW(-size, 0, 0, 0, bold ? FW_BOLD : FW_NORMAL, italic, 0, 0, DEFAULT_CHARSET, OUT_TT_PRECIS, 0, NONANTIALIASED_QUALITY, 0, L"Arial"), of = SelectObject(dc, f);
    memset(px, 0, (size_t)w * h * 4);
    SetTextColor(dc, RGB(255, 255, 255)); SetBkMode(dc, TRANSPARENT);
    wchar_t *s = wide(t); RECT r = { 0, 0, w, h };
    DrawTextW(dc, s, -1, &r, DT_WORDBREAK | DT_NOPREFIX | (align == 1 ? DT_CENTER : align == -1 ? DT_RIGHT : DT_LEFT));
    GdiFlush(); free(s);
    for (int i = 0; i < w * h; i++) out[i] = (px[i] & 0xff) > 127 ? 255 : 0;
    SelectObject(dc, of); SelectObject(dc, om); DeleteObject(f); DeleteObject(m); DeleteDC(dc);
    return 1;
}

// ---- Sound: 9-channel mixer at 44.1 kHz ------------------------------------

#define RATE 44100
#define BLOCK 1024
#define BLOCKS 4
typedef struct { float *s; int n, loop; double pos, step; float vol; } voice;
static voice voices[9];
static CRITICAL_SECTION alock;
static volatile LONG audioOn;

static void mix(short *o) {
    float a[BLOCK]; memset(a, 0, sizeof a);
    EnterCriticalSection(&alock);
    for (int c = 0; c < 9; c++) {
        voice *v = &voices[c];
        for (int i = 0; v->s && i < BLOCK; i++) {
            int k = (int)v->pos;
            if (k >= v->n) {
                if (!v->loop) { free(v->s); v->s = NULL; break; }
                while (v->pos >= v->n) v->pos -= v->n;
                k = (int)v->pos;
            }
            float x = v->s[k], y = v->s[k + 1 < v->n ? k + 1 : k];
            a[i] += (x + (y - x) * (float)(v->pos - k)) * v->vol;
            v->pos += v->step;
        }
    }
    LeaveCriticalSection(&alock);
    for (int i = 0; i < BLOCK; i++) {
        float x = muted ? 0 : a[i]; x = x > 1 ? 1 : x < -1 ? -1 : x;
        o[i] = (short)(x * 32767);
    }
}
static DWORD WINAPI audioThread(LPVOID q) {
    (void)q;
    static short data[BLOCKS][BLOCK];
    WAVEFORMATEX f = { WAVE_FORMAT_PCM, 1, RATE, RATE * 2, 2, 16, 0 };
    HANDLE ev = CreateEventW(NULL, FALSE, FALSE, NULL);
    while (audioOn) {
        HWAVEOUT h;
        // Keep trying without speakers: they may be plugged in later.
        if (waveOutOpen(&h, WAVE_MAPPER, &f, (DWORD_PTR)ev, 0, CALLBACK_EVENT) != MMSYSERR_NOERROR) { Sleep(1000); continue; }
        WAVEHDR hd[BLOCKS]; memset(hd, 0, sizeof hd);
        int ok = 1;
        for (int i = 0; i < BLOCKS; i++) {
            hd[i].lpData = (LPSTR)data[i]; hd[i].dwBufferLength = sizeof data[i];
            waveOutPrepareHeader(h, &hd[i], sizeof hd[i]); hd[i].dwFlags |= WHDR_DONE;
        }
        while (audioOn && ok) {
            for (int i = 0; i < BLOCKS && ok; i++) if (hd[i].dwFlags & WHDR_DONE) {
                hd[i].dwFlags &= ~WHDR_DONE; mix(data[i]);
                ok = waveOutWrite(h, &hd[i], sizeof hd[i]) == MMSYSERR_NOERROR;
            }
            if (ok && WaitForSingleObject(ev, 2000) == WAIT_TIMEOUT) ok = 0;
        }
        waveOutReset(h);
        for (int i = 0; i < BLOCKS; i++) waveOutUnprepareHeader(h, &hd[i], sizeof hd[i]);
        waveOutClose(h);
    }
    CloseHandle(ev);
    return 0;
}
void rp_play(int c, const float *s, int n, double hz, int loop) {
    if (c < 0 || c >= 9 || n <= 0) return;
    float *m = malloc((size_t)n * sizeof *m);
    if (!m) return;
    memcpy(m, s, (size_t)n * sizeof *m);
    EnterCriticalSection(&alock);
    free(voices[c].s);
    voice v = { m, n, loop, 0, hz / RATE, 1 }; voices[c] = v;
    LeaveCriticalSection(&alock);
}
void rp_stop(int c) {
    if (c < 0 || c >= 9) return;
    EnterCriticalSection(&alock); free(voices[c].s); voices[c].s = NULL; LeaveCriticalSection(&alock);
}
void rp_volume(int c, float v) {
    if (c < 0 || c >= 9) return;
    EnterCriticalSection(&alock); voices[c].vol = v; LeaveCriticalSection(&alock);
}

// ---- Window ----------------------------------------------------------------

static void mods(void) { cb.mods(GetKeyState(VK_SHIFT) < 0, GetKeyState(VK_MENU) < 0); }
static void mouse(int kind, LPARAM l) {
    RECT z = zone(); int w = z.right - z.left, h = z.bottom - z.top;
    if (w <= 0 || h <= 0) return;
    int x = (GET_X_LPARAM(l) - z.left) * stageW / w, y = (GET_Y_LPARAM(l) - z.top) * stageH / h;
    x = x < 0 ? 0 : x >= stageW ? stageW - 1 : x; y = y < 0 ? 0 : y >= stageH ? stageH - 1 : y;
    mods(); cb.mouse(kind, x, y);
}
static void choose(void) {
    wchar_t p[32768] = L"", *f = wide(st.filter);
    for (wchar_t *q = f; *q; q++) if (*q == L'|') *q = 0;   // "Games|*.exe|" becomes a double-null-terminated list
    OPENFILENAMEW o; memset(&o, 0, sizeof o);
    o.lStructSize = sizeof o; o.hwndOwner = win; o.lpstrFile = p; o.nMaxFile = 32768; o.lpstrFilter = f;
    o.Flags = OFN_FILEMUSTEXIST | OFN_HIDEREADONLY | OFN_EXPLORER | OFN_NOCHANGEDIR;
    if (GetOpenFileNameW(&o)) openPath(p);
    free(f);
}
static void toggleFull(void) {
    DWORD s = GetWindowLongW(win, GWL_STYLE);
    if (!full) {
        MONITORINFO m = { sizeof m };
        GetWindowPlacement(win, &before); GetMonitorInfoW(MonitorFromWindow(win, MONITOR_DEFAULTTONEAREST), &m);
        SetWindowLongW(win, GWL_STYLE, s & ~WS_OVERLAPPEDWINDOW); SetMenu(win, NULL);
        SetWindowPos(win, HWND_TOP, m.rcMonitor.left, m.rcMonitor.top, m.rcMonitor.right - m.rcMonitor.left, m.rcMonitor.bottom - m.rcMonitor.top, SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
    } else {
        SetWindowLongW(win, GWL_STYLE, s | WS_OVERLAPPEDWINDOW); SetMenu(win, menu); SetWindowPlacement(win, &before);
        SetWindowPos(win, NULL, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
    }
    full = !full;
}
static LRESULT CALLBACK proc(HWND h, UINT m, WPARAM w, LPARAM l) {
    switch (m) {
    case WM_PAINT: paint(); return 0;
    case WM_ERASEBKGND: return 1;
    case WM_SIZE: InvalidateRect(h, NULL, FALSE); return 0;
    case WM_MOUSEMOVE: mouse(0, l); return 0;
    case WM_LBUTTONDOWN: case WM_LBUTTONDBLCLK: SetCapture(h); mouse(1, l); return 0;
    case WM_LBUTTONUP: ReleaseCapture(); mouse(2, l); return 0;
    case WM_KEYDOWN: case WM_KEYUP:
        if (m == WM_KEYDOWN && w == VK_ESCAPE && full) { toggleFull(); return 0; }
        mods(); return 0;
    case WM_SYSKEYDOWN: case WM_SYSKEYUP: mods(); break;
    case WM_CHAR: {
        static wchar_t high; wchar_t u[3] = { (wchar_t)w, 0, 0 }; char s[8] = "";
        if (IS_HIGH_SURROGATE(w)) { high = (wchar_t)w; return 0; }
        if (IS_LOW_SURROGATE(w)) { u[0] = high; u[1] = (wchar_t)w; }
        WideCharToMultiByte(CP_UTF8, 0, u, -1, s, sizeof s, NULL, NULL);
        mods(); cb.key(s); return 0;
    }
    case WM_SETCURSOR:
        if (LOWORD(l) == HTCLIENT) { SetCursor(hidden ? NULL : LoadCursorW(NULL, IDC_ARROW)); return TRUE; }
        break;
    case WM_DROPFILES: {
        wchar_t p[32768]; UINT n = DragQueryFileW((HDROP)w, 0, p, 32768);
        DragFinish((HDROP)w); if (n) { SetForegroundWindow(h); openPath(p); } return 0;
    }
    case WM_COMMAND:
        switch (LOWORD(w)) {
        case ID_OPEN: choose(); break;
        case ID_MUTE: muted = !muted; CheckMenuItem(menu, ID_MUTE, muted ? MF_CHECKED : MF_UNCHECKED); break;
        case ID_FULL: toggleFull(); break;
        case ID_EXIT: PostMessageW(h, WM_CLOSE, 0, 0); break;
        case ID_HELP: { wchar_t *t = wide(st.helptext); MessageBoxW(h, t, L"InsertDisc", MB_OK | MB_ICONINFORMATION); free(t); break; }
        }
        return 0;
    case M_REFRESH: {
        EnterCriticalSection(&lock); pending = 0; int a = fw, b = fh; LeaveCriticalSection(&lock);
        if (a > 0 && b > 0) { stageW = a; stageH = b; }
        InvalidateRect(h, NULL, FALSE); return 0;
    }
    case M_TITLE: SetWindowTextW(h, (wchar_t *)l); free((void *)l); return 0;
    case M_ERROR: { MessageBoxW(h, (wchar_t *)l, L"InsertDisc", MB_OK | MB_ICONWARNING); free((void *)l); return 0; }
    case M_CURSOR: hidden = (int)w; SetCursor(hidden ? NULL : LoadCursorW(NULL, IDC_ARROW)); return 0;
    case M_PRINT: print((page *)l); return 0;
    case WM_DESTROY: PostQuitMessage(0); return 0;
    }
    return DefWindowProcW(h, m, w, l);
}
static void item(HMENU m, UINT id, const char *t) { wchar_t *w = wide(t); AppendMenuW(m, MF_STRING, id, w); free(w); }
static void sub(HMENU m, const char *t) { wchar_t *w = wide(t); AppendMenuW(menu, MF_POPUP, (UINT_PTR)m, w); free(w); }

int rp_run(const rp_callbacks *c, const rp_strings *s, const char *initial) {
    cb = *c; st = *s;
    InitializeCriticalSection(&lock); InitializeCriticalSection(&alock);
    timeBeginPeriod(1);
    HINSTANCE inst = GetModuleHandleW(NULL);
    WNDCLASSEXW k; memset(&k, 0, sizeof k);
    k.cbSize = sizeof k; k.lpfnWndProc = proc; k.hInstance = inst; k.lpszClassName = L"InsertDisc"; k.style = CS_DBLCLKS;
    k.hIcon = LoadIconW(inst, MAKEINTRESOURCEW(1)); k.hIconSm = k.hIcon;
    RegisterClassExW(&k);
    menu = CreateMenu();
    HMENU g = CreatePopupMenu(), h = CreatePopupMenu();
    item(g, ID_OPEN, st.open); item(g, ID_MUTE, st.mute); item(g, ID_FULL, st.full); AppendMenuW(g, MF_SEPARATOR, 0, NULL); item(g, ID_EXIT, st.exit);
    item(h, ID_HELP, st.how); sub(g, st.game); sub(h, st.help);
    ACCEL a[] = { { FCONTROL | FVIRTKEY, 'O', ID_OPEN }, { FCONTROL | FVIRTKEY, 'M', ID_MUTE }, { FVIRTKEY, VK_F11, ID_FULL } };
    accel = CreateAcceleratorTableW(a, 3);
    RECT wa; SystemParametersInfoW(SPI_GETWORKAREA, 0, &wa, 0);
    int aw = wa.right - wa.left, ah = wa.bottom - wa.top, w = 1280, t = 960;
    if (w > aw - 40 || t > ah - 100) { t = ah - 100; w = t * 4 / 3; if (w > aw - 40) { w = aw - 40; t = w * 3 / 4; } }
    if (w < 640) { w = 640; t = 480; }
    RECT r = { 0, 0, w, t }; AdjustWindowRect(&r, WS_OVERLAPPEDWINDOW, TRUE);
    int W = r.right - r.left, H = r.bottom - r.top, X = wa.left + (aw - W) / 2, Y = wa.top + (ah - H) / 2;
    win = CreateWindowExW(WS_EX_ACCEPTFILES, L"InsertDisc", L"InsertDisc", WS_OVERLAPPEDWINDOW, X < wa.left ? wa.left : X, Y < wa.top ? wa.top : Y, W, H, NULL, menu, inst, NULL);
    if (!win) return 1;
    ShowWindow(win, SW_SHOWDEFAULT); UpdateWindow(win);
    audioOn = 1; HANDLE at = CreateThread(NULL, 0, audioThread, NULL, 0, NULL);
    cb.open(initial ? initial : "");
    MSG m;
    while (GetMessageW(&m, NULL, 0, 0) > 0) if (!TranslateAcceleratorW(win, accel, &m)) { TranslateMessage(&m); DispatchMessageW(&m); }
    audioOn = 0; if (at) { WaitForSingleObject(at, 3000); CloseHandle(at); }
    timeEndPeriod(1);
    return 0;
}
#endif
