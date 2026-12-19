// Windows side, in C: window, drawing, sound and printing.
// All strings are UTF-8.
#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef struct {
    void (*open)(const char *path);                  // "" when started without a game
    void (*mouse)(int kind, int x, int y);          // 0 move, 1 press, 2 release
    void (*mods)(int shift, int alt);
    void (*key)(const char *text);
} rp_callbacks;
typedef struct { const char *game, *open, *mute, *full, *exit, *help, *how, *helptext, *filter; } rp_strings;

int  rp_run(const rp_callbacks *cb, const rp_strings *s, const char *initial);
// These can be called from any thread.
void rp_present(const uint32_t *bgrx, int w, int h);
void rp_clear(void);
void rp_title(const char *t);
void rp_error(const char *t);
void rp_cursor(int hidden);
void rp_beep(void);
void rp_close(void);
void rp_choose(void);                               // shows the open dialog
void rp_print(const uint32_t *bgrx, int w, int h);

void rp_play(int ch, const float *samples, int n, double hz, int loop);
void rp_stop(int ch);
void rp_volume(int ch, float v);

int  rp_languages(char *out, int size);              // the user's languages: "es-ES,en-US"
int  rp_text(const char *t, int w, int h, int size, int bold, int italic, int align, uint8_t *out);
#ifdef __cplusplus
}
#endif
