# RXPPing

**Auto-`/ping` al targetear el objetivo del paso actual de RestedXP (RXPGuides).**
Para **WoW Forever**.

Cuando la guía te pide matar un mob o hablar con un NPC, este addon detecta cuál es el objetivo del paso activo y, **en cuanto lo targeteas**, lanza automáticamente el `/ping` que corresponde **sobre ese objetivo**.

| Objetivo del paso | Ping automático |
|---|---|
| Mob hostil (`.mobs`) | `/ping Atacar [@target]` |
| NPC amistoso (`.target`) | `/ping Marcar [@target]` |
| Unitscan / raro | `/ping Atacar [@target]` (configurable) |

## Por qué existe

La macro de objetivo de RXPGuides (`/targetexact Bicho`) no hace `/ping`, y escribirlo a mano cada vez es un coñazo. RXPPing lo hace solo, **solo para el objetivo del paso actual de la guía**.

## Método (igual que Polestar)

El addon sigue el mismo sistema que usa **Polestar** (`QoL/Buttons.lua`):

1. **Palabra de slash del cliente**: se usa `SLASH_PING1`, no un `/ping` fijo. En un cliente traducido tiene su propia palabra.
2. **Selector de unidad `[@target]`**: esto es lo que hace que el ping caiga **sobre el objetivo** y no en el suelo donde tengas el cursor. Sin objetivo, el cliente no envía nada.
3. **Macros seguras**: la línea de ping va dentro de un macro (`SecureActionButtonTemplate`, `type/macrotext`), nunca se llama al slash desde el código de un addon (eso da `ADDON_ACTION_BLOCKED`).

## Tecla / macro de RXP

RXPPing también **engancha el macro personal de RXP** (`RXPTargeting`, el que RXP crea para que lo pongas en tu barra) y le añade las líneas de ping:

```
/targetexact Bicho
/targetexact Otro Bicho
/ping Atacar [@target,harm]
/ping Marcar [@target,help]
/tm !7
/targetlasttarget [dead]
```

Así, **al pulsar la tecla** a la que tengas asignado ese macro, targetea y hace ping en el mismo golpe (también en combate). El orden es el de Polestar: nombres → ping → marca.

Además, los **botones de objetivo en pantalla** de RXP también se les añade el ping (clic izquierdo y derecho).

## NPCs amistosos: la condición 
oharm

Para distinguir un NPC amistoso de un mob en el macro, la línea usa el selector de unidad. En este cliente la condición **[@target,help] no se cumple** para los NPC de misión, así que esa línea se descartaba siempre y los amistosos no recibían ping desde la tecla.

Por eso, como hace Polestar, se usa **[@target,noharm]** («no se le puede atacar»), que sí funciona. Un mob muerto sigue siendo harm, así que no pilla la línea de amistosos.

Si tu cliente lo distinto, puedes cambiar la condición:

`
/rxpping condicion noharm      (por defecto)
/rxpping condicion help
/rxpping condicion             (sin condición: [@target])
`

/rxpping estado enseña las líneas generadas y las banderas del objetivo actual (help/harm/dead), por si quieres comprobarlo.

## Mazmorras y raids

Dentro de una **estancia** el cliente bloquea el /ping y el juego llega a pedirte desactivar el addon. Por eso RXPPing se **apaga solo al entrar** en una mazmorra/raid y **vuelve a funcionar al salir**, sin tocar tu configuración.

/rxpping estancia off si prefieres que siga activo dentro.

## NPCs amistosos en la tecla

El macro de RXP tiene un límite de 255 caracteres y, al añadir el ping, había que recortar nombres. Se recortaban los de los **NPC amistosos** (que van al principio de la lista), así que la tecla no los marcaba. Ahora esos nombres **se preservan** al recortar.

## Mobs muertos

Por defecto **solo se pingean mobs vivos**. Un cadáver targeteable (aún quedan clicables tras matarlos) no dispara el ping, y si el macro de RXP se queda sobre uno, lo suelta antes de hacer ping (/cleartarget [dead,harm]).

Esto aplica **solo a mobs** — los NPCs amistosos se siguen pingeando aunque estén muertos, por si hay que entregar algo.

/rxpping muertos off si prefieres que también pingee cadáveres.

## Sigilo

Funciona con mobs **en sigilo**: el ping se dispara al cambiar de objetivo, no depende de nameplates. Si la macro `/targetexact` (o tu teclado) selecciona al mob en sigilo, RXPPing hace el ping.

## Instalación

1. Descarga el ZIP del [release](../../releases).
2. Descomprímelo en `World of Warcraft/_forever_/Interface/AddOns/`.
3. Debe quedar `Interface/AddOns/RXPPing/`.
4. Reinicia el cliente y activa **RXPPing** en el menú de addons.

## Comandos

| Comando | Qué hace |
|---|---|
| `/rxpping` (o `/rpp`) | Activa / desactiva |
| `/rxpping ahora` | Ping manual al objetivo actual (si es de la guía) |
| `/rxpping test` | Ping de prueba (muestra la línea que usa) |
| `/rxpping estado` | Estado y configuración |
| `/rxpping macro on\|off` | Añadir/quitar el ping del macro de RXP |
| `/rxpping tipo <tipo> <ping>` | Cambia el ping de una categoría |
| `/rxpping tipo on\|off` | Incluye o no el tipo en la línea |
| `/rxpping formato <patrón>` | Cambia el patrón (`{cmd}` `{tipo}` `{unit}`) |
| `/rxpping sonido on\|off` | Sonido al hacer ping |
| `/rxpping ayuda` | Ayuda |

### Tipos de objetivo

`mob` · `friendly` · `unitscan` · `rare`

### Ejemplos

```
/rxpping tipo rare Alerta
/rxpping tipo friendly Marcar
/rxpping formato {cmd} {unit}
```

`/rxpping formato {cmd} {unit}` deja la línea exactamente como Polestar (`/ping [@target]`, el tipo lo decide el cliente según el objetivo).

## Configuración por defecto

```
mob      → Atacar
friendly → Marcar
unitscan → Atacar
rare     → Atacar
```

Anti-spam: 3 s por unidad y 0.8 s entre pings. Se guarda por personaje (`SavedVariables`).

## Requisitos

- Cliente **WoW Forever** (con el comando `/ping`).
- **RXPGuides / RestedXP** instalado.

## Licencia

MIT — ver `LICENSE`.
