<img src="icon.png" width="128" alt="">

# InsertDisc

**Abre en los Mac y los Windows de hoy los juegos en CD-ROM de los 90 hechos con Macromedia Director.**

[English](README.md) · [Descargar](https://github.com/emiliomunozp/InsertDisc/releases)

## Para qué vale

Muchos CD-ROM infantiles y educativos de los 90 se hicieron con Macromedia Director. Eran programas de 16 bits para Windows 3.1 o para los Mac clásicos, y los ordenadores actuales ya no pueden abrirlos.

InsertDisc lee los archivos originales del juego y los muestra en una ventana normal: gráficos, sonido, animaciones y la lógica, escrita en Lingo, el lenguaje de Director. No es un emulador ni una máquina virtual, y no necesita un Windows antiguo.

Es un proyecto sin ánimo de lucro que nace del cariño a esos juegos.

## Cómo se usa

1. Abre InsertDisc.
2. Mete el CD del juego o busca su carpeta. Si has copiado el juego, copia la carpeta entera, no solo el `.EXE`.
3. Pulsa **Abrir…** y elige el `.EXE` original del juego, o arrástralo a la ventana. No elijas `SETUP` ni `INSTALL`.

Nada más. Si el juego no tiene `.EXE`, elige su primera película `.DIR` o `.DXR`. Para probar la app sin ningún juego, abre `DEMO.DIR`.

InsertDisc usa el idioma de tu ordenador: español, inglés, francés, alemán, italiano, portugués o catalán. En cualquier otro idioma sale en inglés. Las traducciones se han hecho con IA, así que se agradecen correcciones. Los juegos siguen en su propio idioma.

Las apps no llevan un certificado de pago, así que la primera vez verás un aviso:

- **Windows:** «Más información» → «Ejecutar de todas formas». Descomprime la carpeta entera y deja los archivos juntos.
- **macOS 13 o posterior:** ábrela una vez y luego ve a Ajustes del Sistema → Privacidad y seguridad → «Abrir igualmente».

## Aquí no hay ningún juego

Este repositorio contiene solo código y dibujos propios. **No incluye gráficos, sonidos, guiones ni programas de ningún juego, y no ayuda a conseguirlos.** Necesitas tu propia copia original.

## Qué juegos funcionan

| Juego | Versión probada | Estado |
|---|---|---|
| *El Mundo de Ozzie* (*Ozzie's World*), Digital Impact | Edición española para Windows, Director 5 | Se abre desde su `.EXE` original. Los 25 minijuegos se completan en las pruebas automáticas en macOS. Falta jugarlo entero a mano y probarlo en Windows |
| *Hamsterland* | CD en inglés y español para Windows, Director 4, con vídeos QuickTime | Se abre desde su `.EXE` original. Los 232 vídeos se descodifican igual que con FFmpeg. Todas las escenas se han ejecutado en pruebas automáticas en macOS. Falta jugarlo entero a mano y probarlo en Windows |
| *Los juegos lógicos de Gordi*, Compedia | Edición española para Windows, Director 4 | Funciona en las pruebas automáticas en macOS si está el archivo `SUPERM.INI` que escribía su instalador. Falta probarlo en Windows |

Otros juegos de **Director 4 y 5** pueden abrirse, pero lo normal es que les falten cosas: el motor implementa lo que necesitan estos juegos. Todavía no admite Director 3, 6 ni posteriores, ni Xtras. Del vídeo digital, solo QuickTime con los códecs *Graphics* (smc) y *Animation* (rle de 8 bits).

La app de macOS puede guardar la partida en cualquier momento y continuarla después, aunque el juego original no lo permitiera. La de Windows todavía no.

Director 4, los vídeos y el guardado son posteriores a la versión 0.2.0: de momento hay que compilar la app desde el código para tenerlos.

En *El Mundo de Ozzie*, **Mayús + clic** en un objeto abre su experimento o su minijuego, y la **barra espaciadora** salta las introducciones.

## Compilación y derechos

Las instrucciones para compilar y la organización del código están en el [README en inglés](README.md#building).

El código se publica con [licencia MIT](LICENSE), que cubre solo este repositorio. Los juegos nombrados aquí, sus personajes y sus contenidos pertenecen a sus titulares. Macromedia Director es una marca de Adobe. Este proyecto no está afiliado a ninguno de ellos ni cuenta con su respaldo.

Si tienes derechos sobre alguno de estos juegos y quieres comentar algo, abre una incidencia (*issue*).
