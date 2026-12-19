// Parte de Windows escrita en C: ventana, dibujo, sonido e impresión.
// Todos los textos van en UTF-8.
#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef struct {
    void (*open)(const char *path);                  // "" al arrancar sin juego
    void (*mouse)(int kind, int x, int y);          // 0 mover, 1 pulsar, 2 soltar
    void (*mods)(int shift, int alt);
    void (*key)(const char *text);
} rp_callbacks;
typedef struct { const char *game, *open, *mute, *full, *exit, *help, *how, *helptext, *filter, *cannot; } rp_strings;

int  rp_run(const rp_callbacks *cb, const rp_strings *s, const char *initial);
// Se pueden llamar desde cualquier hilo.
void rp_present(const uint32_t *bgrx, int w, int h);
void rp_clear(void);
void rp_title(const char *t);
void rp_error(const char *t);
void rp_cursor(int hidden);
void rp_beep(void);
void rp_close(void);
void rp_choose(void);                               // abre el diálogo de elegir juego
void rp_print(const uint32_t *bgrx, int w, int h);

void rp_play(int ch, const float *samples, int n, double hz, int loop);
void rp_stop(int ch);
void rp_volume(int ch, float v);

int  rp_text(const char *t, int w, int h, int size, int bold, int italic, int align, uint8_t *out);
#ifdef __cplusplus
}
#endif
