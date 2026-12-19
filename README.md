<img src="Motor/icono.png" width="128" alt="">

# MuseOS

**Un motor nativo para macOS que vuelve a hacer funcionar juegos de los 90 hechos con Macromedia Director.**

*A native macOS engine that brings 1990s Macromedia Director games back to life. You need your own copy of the game: no game files are included.*

## Para qué vale

Muchos juegos educativos en CD-ROM de los 90 se hicieron con Macromedia Director. Eran programas de 16 bits para Windows 3.1 o para los Mac clásicos, y los ordenadores actuales ya no pueden abrirlos.

MuseOS lee los archivos originales del juego (`.DXR`) y los ejecuta en un Mac actual, sin emulador ni máquina virtual. Interpreta los gráficos, los sonidos, las animaciones y la lógica, que está escrita en Lingo, el lenguaje de Director.

El proyecto nace del cariño a esos juegos. No tiene ánimo de lucro.

## Aquí no hay ningún juego

Este repositorio contiene solo código propio. **No incluye gráficos, sonidos, guiones ni ejecutables de ningún juego, y no ayuda a conseguirlos.** Necesitas tu propia copia original.

## Estado

De momento se ha probado con un único juego:

| Juego | Versión | Estado |
|---|---|---|
| *El Mundo de Ozzie* (*Ozzie's World*), Digital Impact | Edición española para Windows, Director 5 | Los 25 minijuegos se completan en las pruebas automáticas. Falta repasar a mano la app: imagen, sonido e impresión |

Otros juegos de Director 5 podrían funcionar en parte, pero lo normal es que les falten funciones: el motor implementa lo que usa Ozzie. No admite vídeo digital, Xtras ni paletas propias.

## Cómo se usa

Hacen falta macOS 13 o posterior y Xcode.

```bash
./construir.sh Ozzie
```

La app se crea en la carpeta `Apps`. Al abrirla por primera vez te pide la carpeta o el CD del juego, y lo recuerda.

Para añadir otro juego, crea `Juegos/<Nombre>/juego.json` con su título, la película de inicio y un texto de ayuda.

### En El Mundo de Ozzie

- **Mayús + clic** en un objeto abre su experimento o su minijuego.
- La **barra espaciadora** salta las introducciones.

## Cómo está hecho

- `Motor/Sources/DirectorCore`: lectura de los archivos RIFX, reparto, partitura, dibujo y máquina virtual de Lingo.
- `Motor/Sources/JuegoApp`: la app de macOS (ventana, sonido, impresión).
- `Motor/Sources/Pruebas`: ejecuta un juego sin ventana y con reloj simulado, e incluye jugadores automáticos para los minijuegos de Ozzie.
- `herramientas`: utilidades en Python para estudiar los archivos.

```bash
cd Motor
swift run -c release Pruebas <carpeta del juego> GANAR
```

El código se ha escrito con la ayuda de Claude, de Anthropic.

## Derechos

El código se publica con [licencia MIT](LICENSE), que cubre solo este código.

*Ozzie's World*, sus personajes y sus contenidos pertenecen a sus titulares. Macromedia Director es una marca de Adobe. Este proyecto no está afiliado a ninguno de ellos ni cuenta con su respaldo.

Si tienes derechos sobre alguno de estos juegos y quieres comentar algo, abre una incidencia (*issue*) en este repositorio.
