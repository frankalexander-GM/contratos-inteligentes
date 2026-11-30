# ⛓️ Contratos Inteligentes — Máquina Expendedora, Token ERC-20 y Almacenamiento

Proyecto educativo de **Solidity** con **3 contratos inteligentes de nivel avanzado** y una **interfaz web** para interactuar con ellos a través de MetaMask. Todo el código está organizado **en capas** (cada cosa en su sitio), comentado en español y compilado contra **OpenZeppelin Contracts v5.6** con el compilador **0.8.28**, la misma combinación que usa Remix por defecto.

> 🎨 **Interfaz rediseñada para personas sin conocimientos técnicos**: la app web ahora incluye un **modo demo** que carga datos de ejemplo al abrir (productos en la tienda, saldo de moneda y notas) para que puedas probarla **sin instalar nada ni desplegar contratos** — comprar, crear productos, enviar monedas y guardar notas funcionan de verdad en demo. Además: **guía de primer uso paso a paso** (oculta por defecto), **idioma sencillo** (sin jerga como "ERC-20", "pull payments" o "wei"), **modal de confirmación** antes de cada acción, **traducción de errores a frases claras** y diseño **responsive** que se ve bien en el móvil. Para usar los contratos reales en la blockchain, conecta MetaMask y pega las 3 direcciones (la app cambia automáticamente a modo real).

| Contrato | Capa | Qué hace |
|---|---|---|
| `MaquinaExpendedora` | Venta | Productos con precio y stock que se compran pagando en ETH, con cambio recuperable |
| `MiToken` | Dinero | Token ERC-20 con emisión limitada (suministro máximo) y quema de tokens |
| `AlmacenamientoDatos` | Datos | Registro clave → valor con autoría, sello de tiempo y borrado lógico |

---

## 📂 Estructura del repositorio (en capas)

```
contratos-inteligentes/
├── app/                            # CAPA DE PRESENTACIÓN · interfaz web (sin build)
│   ├── index.html                  #   todo en uno: tienda + moneda + notas (pestañas)
│   ├── tienda.html                 #   solo la 🛒 Máquina Expendedora
│   ├── moneda.html                 #   solo la 🪙 Moneda Digital (MiToken)
│   └── notas.html                  #   solo el 📝 Bloc de notas (Almacenamiento)
├── abis/                           # CAPA DE INTEGRACIÓN · ABIs reales generados al compilar
│   ├── MiToken.json
│   ├── AlmacenamientoDatos.json
│   └── MaquinaExpendedora.json
├── contracts/                      # CAPA DE LÓGICA DE NEGOCIO · Solidity
│   ├── token/
│   │   └── MiToken.sol
│   ├── almacenamiento/
│   │   └── AlmacenamientoDatos.sol
│   └── maquina-expendedora/
│       └── MaquinaExpendedora.sol
├── README.md                       # Este documento
├── LICENSE                         # Licencia MIT
└── .gitignore
```

**Filosofía de capas.** La lógica de negocio vive solo en `contracts/`; la interfaz vive solo en `app/` (dentro está separada en sus propias capas: utilidades → configuración → servicio Web3 → servicios de contratos → lógica por pestaña → render); y los `abis/` son el puente entre ambos mundos, generados por el compilador para que la interfaz y los contratos nunca diverjan.

---

## 📜 Los 3 contratos

### 1. `MaquinaExpendedora.sol` 🥤

El corazón del proyecto. El propietario crea productos con precio (en wei) y stock; cualquier usuario compra enviando ETH.

| Función | Quién | Descripción |
|---|---|---|
| `crearProducto(nombre, precio, stock)` | Propietario | Da de alta un producto (id incremental desde 1) |
| `reponerStock(id, cantidad)` | Propietario | Añade unidades al stock |
| `actualizarPrecio(id, precio)` | Propietario | Cambia el precio en wei |
| `cambiarEstado(id, activo)` | Propietario | Activa / desactiva la venta |
| `comprar(id)` `{value: …}` | Cualquiera | Compra 1 unidad pagando ETH (≥ precio) |
| `reclamarCambio()` | Comprador | Retira el ETH que le sobró de una compra |
| `retirarGanancias()` | Propietario | Retira las ganancias acumuladas |
| `consultarProducto(id)` · `listarProductos(desde, hasta)` · `saldoContrato()` | Lectura | Consultas del catálogo |

**Patrones avanzados que aplica:**

- **Pull payments (pagos por retiro):** si pagas de más, el cambio *no* se envía dentro de la compra: se registra en `cambioPendiente[comprador]` y cada uno lo reclama con `reclamarCambio()`. Así un destinatario hostil jamás puede bloquear la compra rebotando el reembolso.
- **Checks → Effects → Interactions:** todo el estado se actualiza *antes* de mover ETH.
- **`nonReentrant`** (OpenZeppelin `ReentrancyGuard`) en las 3 funciones que mueven fondos.
- **Errores personalizados** (`error PagoInsuficiente(uint256, uint256)`) en vez de `require`: menos gas y errores tipados que la interfaz puede mostrar.
- **Eventos** para cada acción (`ProductoComprado`, `CambioReclamado`, `GananciasRetiradas`, …), que la interfaz muestra en su registro de actividad.

### 2. `MiToken.sol` 🪙

ERC-20 construido sobre la base auditada de OpenZeppelin (`ERC20`, `ERC20Burnable`, `Ownable`), con dos reglas propias:

| Función | Quién | Descripción |
|---|---|---|
| `constructor(nombre, símbolo, suministroInicial, suministroMáximo)` | Despliegue | Acuña el suministro inicial para quien despliega |
| `emitir(destino, cantidad)` | Propietario | Acuña tokens **sin superar jamás** el `suministroMaximo` |
| `quemar(cantidad)` | Cualquiera | Destruye tokens propios (reduce el suministro) |
| `quemarDesde(cuenta, cantidad)` | Con permiso | Quema tokens de otro usando su `approve` |
| `transfer`, `approve`, `transferFrom`, `balanceOf`, `totalSupply`… | Estándar | Heredados de OpenZeppelin ERC-20 (18 decimales) |

El techo de emisión es `immutable` (se fija en el despliegue y nunca cambia) y el intento de superarlo revierte con el error `LimiteSuministroExcedido(suministroActual, cantidad, suministroMaximo)`.

### 3. `AlmacenamientoDatos.sol` 🗄️

Una "mini base de datos" on-chain de pares clave → valor, pensada para demostrar patrones de datos en Solidity:

| Función | Descripción |
|---|---|
| `guardar(clave, valor)` | Crea la entrada, o **actualiza** el valor si la clave ya está activa |
| `obtener(id)` · `buscarPorClave(clave)` | Lectura de entradas activas |
| `listar(indice, cantidad)` · `entradasDe(autor, indice, cantidad)` | **Paginación** para no saturar el gas |
| `eliminar(id)` | Borrado **lógico** (solo su autor o el propietario) |
| `totalEntradas`, `entradasActivas`, `escriturasPorAutor` | Métricas del registro |

Detalles técnicos: las claves se indexan por `keccak256` para buscar en gas constante, cada entrada guarda autoría y sellos de tiempo (`uint64`), los valores se limitan a 280 caracteres y la eliminación es lógica porque en blockchain nada se borra de verdad: la transacción original siempre queda en el historial.

---

## 🚀 Despliegue en Remix, paso a paso

### Paso 0 · Elige dónde desplegar (importante)

| Opción | ¿Sirve para probar los contratos en Remix? | ¿Sirve para la interfaz web con MetaMask? |
|---|---|---|
| **VM de Remix** (por defecto) | ✅ Sí, al instante y sin ETH real | ❌ No: la VM vive dentro de Remix y **MetaMask no puede hablar con ella** |
| **Sepolia** (testnet, recomendado) | ✅ | ✅ Sí: necesitas ETH de prueba de un faucet (p. ej. Google Cloud Web3 faucet o `faucet.sepolia.dev`) |
| **Ganache local** (`127.0.0.1:8545`) | ✅ | ✅ Sí: MetaMask → redes → añadir red → RPC `http://127.0.0.1:8545`, cadena 1337 |

> 💡 Si solo quieres ver los contratos funcionar, usa la VM de Remix. Si quieres ver la **interfaz web conectada**, despliega en **Sepolia** (o Ganache local).

### Paso 1 · Cargar los contratos

1. Abre <https://remix.ethereum.org>.
2. En el explorador de archivos crea, dentro de una carpeta `contracts/`, los archivos `MiToken.sol`, `AlmacenamientoDatos.sol` y `MaquinaExpendedora.sol` y pega el contenido de cada archivo de este repositorio.
3. Los `import "@openzeppelin/contracts/…"` se resuelven solos: Remix descarga OpenZeppelin automáticamente al compilar (no hay que instalar nada).

### Paso 2 · Compilar

1. Pestaña **Solidity Compiler**.
2. Versión del compilador: **0.8.28** (o cualquier 0.8.20+).
3. Activa *Enable optimization* (200 runs).
4. Pulsa **Compile** para cada archivo. Deben compilar sin errores ni advertencias.

### Paso 3 · Desplegar

1. Pestaña **Deploy & Run Transactions** → *Environment*:
   - Para la interfaz web: **"Injected Provider - MetaMask"** con la red Sepolia seleccionada en MetaMask (o Ganache local).
   - Para probar rápido dentro de Remix: **"Remix VM (Shanghai)"**.
2. Argumentos de despliegue:
   - `MiToken`: `_nombre` = `Mi Token`, `_simbolo` = `MTK`, `_suministroInicial` = `1000000000000000000000` (1000 tokens), `_suministroMaximo` = `10000000000000000000000` (10000 tokens). Los valores van **con 18 decimales** porque es lo que espera el contrato.
   - `AlmacenamientoDatos`: sin argumentos.
   - `MaquinaExpendedora`: sin argumentos.
3. Pulsa **Deploy** y confirma en MetaMask.
4. Copia las 3 direcciones desplegadas (botón de copiar junto a cada contrato en "Deployed Contracts").

### Paso 4 · Conectar la interfaz

1. Sirve la carpeta `app/` con un servidor local (recomendado, porque MetaMask funciona mejor en `http://` que en `file://`):

   ```bash
   cd contratos-inteligentes/app
   python3 -m http.server 8000
   # abre http://localhost:8000 en tu navegador
   ```

   (Con `npx serve` o cualquier servidor estático funciona igual.)

2. Pega las 3 direcciones en el panel **"Conexión con los contratos"** y pulsa **💾 Guardar** (se recuerdan en tu navegador).
3. Pulsa **🦊 Conectar cartera** y acepta la conexión.
4. ¡Listo! El propietario verá los paneles de administración automáticamente (la interfaz compara tu cuenta con `owner()` de cada contrato).

### Paso 5 · Flujos de prueba sugeridos

1. **Máquina (dueño):** crea un producto ("Refresco de cola", `0.01` ETH, stock `10`).
2. **Máquina (usuario):** compra pagando de más (p. ej. `0.015` ETH) → verás `0.005` en *cambio pendiente* → pulsa **Reclamar cambio** y recíbelo.
3. **Máquina (dueño):** repón stock, cambia precio, desactiva un producto y retira ganancias.
4. **Token (dueño):** emite tokens a otra cuenta; cualquiera puede quemar los suyos (mira cómo baja el suministro total).
5. **Almacenamiento:** guarda `favorito = pizza con piña 🍍`, vuelve a guardarlo con otro valor (verás que se **actualiza**, no duplica), búscalo por clave, lista la página y elimínalo (queda como "Eliminada" en el listado).

---

## 🖥️ Cómo está construida la interfaz (`app/`)

Hay **dos formas de abrir la misma app**: `index.html` reúne los tres contratos en pestañas, y cada página individual (`tienda.html`, `moneda.html`, `notas.html`) muestra solo su contrato con su propia configuración. Todas son archivos HTML autocontenidos (sin build, sin frameworks de instalación), organizados internamente en capas:

| Capa JS | Qué hace |
|---|---|
| `Capa 0 · Utilidades` | Formateo, toasts, registro de actividad, **traducción de errores del contrato a español sencillo**, **modal de confirmación** antes de cada transacción |
| `Capa 1 · Configuración` | ABIs reales (los de `abis/`, inyectados al generar) y mapa de redes/explorers |
| `Capa 2 · Web3` | Conexión EIP-1193 con MetaMask vía `ethers.BrowserProvider`, escucha `accountsChanged` / `chainChanged`, **muestra tu saldo ETH** en la cabecera |
| `Capa 3 · Contratos` | Instancia `ethers.Contract` para leer y para escribir, valida direcciones, guarda en `localStorage` |
| `Capa 4 · Lógica por pestaña` | `MaquinaUI`, `TokenUI`, `AlmacenUI`: una acción = una función, cada una construye una **descripción amable** para el modal de confirmación |
| `Capa 5 · Render` | Pestañas, tarjetas de productos con emoji, tabla de entradas, paneles de propietario, **guía de onboarding de 3 pasos** |

La librería `ethers.js v6` se carga por CDN; todo lo demás es código propio. Si no detecta MetaMask o no hay internet para el CDN, muestra un banner explicativo en lugar de romperse.

### ✨ Qué hace la interfaz más fácil para personas comunes

- **Modo demo (lo más importante)**: al abrir la app **ya tiene todo cargado** — 5 productos en la tienda, 250 monedas en tu saldo y 3 notas guardadas — sin que tengas que instalar MetaMask ni desplegar nada. Puedes comprar (el stock baja de verdad), pagar de más y reclamar el cambio, crear productos, enviar/destruir monedas y guardar/buscar/borrar notas. Todo funciona en memoria con datos de ejemplo. Un aviso "🧪 Modo demo" deja claro que no hay dinero real. Para pasar a modo real, conecta MetaMask y pega las 3 direcciones: la app cambia sola.
- **Guía de primer uso**: un panel plegable explica en 3 pasos cómo instalar MetaMask, conseguir ETH de prueba en Sepolia y conectar. Está oculto por defecto para no estorbar.
- **Idioma sencillo**: la "Máquina expendedora" se llama **Tienda**, el "Token ERC-20" se llama **Moneda**, el "Almacenamiento on-chain" se llama **Bloc de notas**. Nunca se muestra "wei": todo en ETH y en unidades legibles.
- **Confirmación antes de cada acción**: antes de cualquier transacción aparece un modal que dice exactamente qué va a pasar (p. ej. *"Vas a comprar 1 × Refresco de cola pagando 0.001 ETH. Es el precio exacto."*). En modo demo el aviso recuerda que no se usa dinero real; en modo real avisa de la comisión de red. Solo se ejecuta si pulsas **"Sí, continuar"**.
- **Errores traducidos**: si el contrato rechaza la operación (pago insuficiente, sin stock, sin permiso…), el mensaje se traduce a una frase clara en español, no a un código técnico.
- **Tu saldo visible**: la cabecera muestra tu cuenta y cuántos ETH tienes, para que sepas si te puedes permitir la compra.
- **Diseño responsive**: botones grandes (mínimo 44 px de alto, tocables en el móvil), tarjetas con iconos, y todo se reorganiza en una sola columna en pantallas estrechas.

---

## 🛡️ Resumen de buenas prácticas aplicadas

- **OpenZeppelin v5 auditado** como base (`ERC20`, `Ownable`, `ReentrancyGuard`).
- **Reentrancia:** guard explícito + orden comprobaciones → efectos → interacciones + pagos por retiro.
- **Errores personalizados** con datos, en español y tipados (más baratos que strings).
- **Eventos** en toda escritura de estado (la interfaz se entera de todo con ellos).
- **NatSpec completo** (`@title`, `@notice`, `@dev`, `@param`, `@return`) en los 3 contratos.
- **Validaciones de entrada** (nombres no vacíos, precios > 0, rangos de paginación, máximos de longitud).
- **Paginación** en lecturas para no exceder el gas en arrays grandes.
- **Sin dependencias innecesarias:** el proyecto no necesita `npm install` para desplegarse en Remix.

## ⚠️ Aviso de seguridad

Proyecto **educativo**: está probado en compilación y en redes de prueba, pero **no ha pasado una auditoría profesional**. No lo despliegues en mainnet ni con dinero real sin una revisión de seguridad.

## 📄 Licencia

MIT — ver [LICENSE](LICENSE).
