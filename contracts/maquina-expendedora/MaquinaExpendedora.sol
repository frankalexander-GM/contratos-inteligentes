// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/// @title MaquinaExpendedora — Venta de productos pagando en ETH.
/// @notice Máquina expendedora on-chain: el propietario crea productos con un
///         precio y un stock, y cualquier usuario los compra enviando ETH.
///         Si el usuario paga de más, el cambio queda registrado y puede
///         reclamarlo él mismo con `reclamarCambio` (patrón "pull payments"),
///         de modo que un reembolso fallido nunca bloquea una compra.
/// @dev    Usa `nonReentrant` en toda función que mueva fondos y sigue el orden
///         "comprobaciones → efectos → interacciones" para prevenir reentrancia.
contract MaquinaExpendedora is Ownable, ReentrancyGuard {
    // ══════════════════════════════ Errores ══════════════════════════════

    /// @notice No existe un producto con ese identificador.
    /// @param id Id consultado (los ids válidos empiezan en 1).
    error ProductoInexistente(uint256 id);

    /// @notice El producto existe pero está desactivado para la venta.
    error ProductoInactivo(uint256 id);

    /// @notice No queda stock suficiente del producto.
    /// @param disponible Unidades que quedan (0 en la compra actual).
    error SinStockSuficiente(uint256 disponible);

    /// @notice El ETH enviado no alcanza para pagar el precio del producto.
    /// @param enviado Wei recibidos en la transacción.
    /// @param precio  Precio del producto en wei.
    error PagoInsuficiente(uint256 enviado, uint256 precio);

    /// @notice El precio indicado no es válido (0 en wei).
    error PrecioInvalido(uint256 precio);

    /// @notice El nombre del producto está vacío.
    error NombreInvalido();

    /// @notice La cantidad indicada no es válida (0 unidades).
    error CantidadInvalida(uint256 cantidad);

    /// @notice No hay ETH pendiente de devolver a quien llama.
    error SinCambioPendiente();

    /// @notice El propietario no tiene ganancias acumuladas que retirar.
    error SinGananciasQueRetirar();

    /// @notice El envío de ETH hacia `destino` falló.
    /// @param destino Dirección destinataria.
    /// @param cantidad Wei que se intentaron enviar.
    error EnvioDeFondosFallido(address destino, uint256 cantidad);

    // ═══════════════════════════════ Tipos ═══════════════════════════════

    /// @notice Producto a la venta en la máquina.
    /// @param id     Identificador único (empieza en 1).
    /// @param nombre Nombre comercial del producto.
    /// @param precio Precio por unidad en wei (1 ETH = 1e18 wei).
    /// @param stock  Unidades disponibles.
    /// @param activo `true` si el producto se puede comprar.
    struct Producto {
        uint256 id;
        string nombre;
        uint256 precio;
        uint256 stock;
        bool activo;
    }

    // ═══════════════════════════════ Estado ══════════════════════════════

    /// @notice Número de productos creados (ids asignados).
    uint256 public totalProductos;

    /// @notice Ganancias acumuladas (wei) listas para que el propietario las retire.
    uint256 public gananciasAcumuladas;

    /// @notice ETH que la máquina debe devolver a cada comprador que pagó de más.
    mapping(address => uint256) public cambioPendiente;

    mapping(uint256 => Producto) private _productos;

    // ═══════════════════════════════ Eventos ═════════════════════════════

    /// @notice El propietario creó un producto nuevo.
    event ProductoCreado(uint256 indexed id, string nombre, uint256 precio, uint256 stock);

    /// @notice Un usuario compró una unidad del producto `id`.
    event ProductoComprado(
        address indexed comprador,
        uint256 indexed id,
        string nombre,
        uint256 precioPagado,
        uint256 cambioADevolver
    );

    /// @notice El propietario repuso stock de un producto.
    event StockRepuesto(uint256 indexed id, uint256 cantidad, uint256 stockTotal);

    /// @notice El propietario cambió el precio de un producto.
    event PrecioActualizado(uint256 indexed id, uint256 precioAnterior, uint256 precioNuevo);

    /// @notice El propietario activó o desactivó la venta de un producto.
    event EstadoCambiado(uint256 indexed id, bool activo);

    /// @notice Un comprador reclamó su cambio pendiente.
    event CambioReclamado(address indexed comprador, uint256 cantidad);

    /// @notice El propietario retiró ganancias acumuladas.
    event GananciasRetiradas(address indexed propietario, uint256 cantidad);

    // ═════════════════════════════ Constructor ═══════════════════════════

    /// @notice Quien despliega la máquina se convierte en su propietario.
    constructor() Ownable(msg.sender) {}

    // ═══════════════════════════ Administración ══════════════════════════

    /**
     * @notice Crea un producto nuevo en la máquina (solo propietario).
     * @param nombre Nombre del producto (no vacío).
     * @param precio Precio por unidad en wei (mayor que 0).
     * @param stock  Unidades iniciales (mayor que 0).
     */
    function crearProducto(string calldata nombre, uint256 precio, uint256 stock) external onlyOwner {
        if (bytes(nombre).length == 0) revert NombreInvalido();
        if (precio == 0) revert PrecioInvalido(precio);
        if (stock == 0) revert CantidadInvalida(stock);

        totalProductos += 1;
        _productos[totalProductos] = Producto({
            id: totalProductos,
            nombre: nombre,
            precio: precio,
            stock: stock,
            activo: true
        });
        emit ProductoCreado(totalProductos, nombre, precio, stock);
    }

    /**
     * @notice Añade `cantidad` unidades al stock del producto `id`.
     */
    function reponerStock(uint256 id, uint256 cantidad) external onlyOwner {
        Producto storage producto = _productoValido(id);
        if (cantidad == 0) revert CantidadInvalida(cantidad);

        producto.stock += cantidad;
        emit StockRepuesto(id, cantidad, producto.stock);
    }

    /**
     * @notice Cambia el precio del producto `id` a `precioNuevo` (en wei).
     */
    function actualizarPrecio(uint256 id, uint256 precioNuevo) external onlyOwner {
        Producto storage producto = _productoValido(id);
        if (precioNuevo == 0) revert PrecioInvalido(precioNuevo);

        uint256 precioAnterior = producto.precio;
        producto.precio = precioNuevo;
        emit PrecioActualizado(id, precioAnterior, precioNuevo);
    }

    /**
     * @notice Activa o desactiva la venta del producto `id`.
     */
    function cambiarEstado(uint256 id, bool activo) external onlyOwner {
        Producto storage producto = _productoValido(id);

        producto.activo = activo;
        emit EstadoCambiado(id, activo);
    }

    // ═══════════════════════════════ Compra ══════════════════════════════

    /**
     * @notice Compra una unidad del producto `id` enviando ETH en `msg.value`.
     * @dev    Si se paga de más, el exceso se acumula en `cambioPendiente` y se
     *         reclama con `reclamarCambio`. Esta función no envía ETH a nadie,
     *         por lo que ningún destinatario hostil puede bloquear la compra.
     */
    function comprar(uint256 id) external payable nonReentrant {
        Producto storage producto = _productoValido(id);
        if (!producto.activo) revert ProductoInactivo(id);
        if (producto.stock == 0) revert SinStockSuficiente(0);
        if (msg.value < producto.precio) revert PagoInsuficiente(msg.value, producto.precio);

        // Efectos: actualizar estado antes de cualquier interacción.
        producto.stock -= 1;
        gananciasAcumuladas += producto.precio;

        uint256 cambio = msg.value - producto.precio;
        if (cambio > 0) {
            cambioPendiente[msg.sender] += cambio;
        }

        emit ProductoComprado(msg.sender, id, producto.nombre, producto.precio, cambio);
    }

    /**
     * @notice Reclama el ETH pendiente de devolución por compras pagadas de más.
     */
    function reclamarCambio() external nonReentrant {
        uint256 cantidad = cambioPendiente[msg.sender];
        if (cantidad == 0) revert SinCambioPendiente();

        cambioPendiente[msg.sender] = 0;
        (bool ok, ) = msg.sender.call{value: cantidad}("");
        if (!ok) {
            // Se restaura el crédito para que el usuario lo reintente después.
            cambioPendiente[msg.sender] = cantidad;
            revert EnvioDeFondosFallido(msg.sender, cantidad);
        }
        emit CambioReclamado(msg.sender, cantidad);
    }

    /**
     * @notice Retira las ganancias acumuladas por ventas (solo propietario).
     * @dev    Solo se envía lo contabilizado en `gananciasAcumuladas`; el ETH
     *         retenido como cambio pendiente de los compradores nunca se toca.
     */
    function retirarGanancias() external onlyOwner nonReentrant {
        uint256 cantidad = gananciasAcumuladas;
        if (cantidad == 0) revert SinGananciasQueRetirar();

        gananciasAcumuladas = 0;
        (bool ok, ) = msg.sender.call{value: cantidad}("");
        if (!ok) {
            // Se restauran las ganancias para que el propietario reintente después.
            gananciasAcumuladas = cantidad;
            revert EnvioDeFondosFallido(msg.sender, cantidad);
        }
        emit GananciasRetiradas(msg.sender, cantidad);
    }

    // ═══════════════════════════════ Lectura ═════════════════════════════

    /// @notice Devuelve los datos del producto `id`.
    function consultarProducto(uint256 id) external view returns (Producto memory) {
        if (id == 0 || id > totalProductos) revert ProductoInexistente(id);
        return _productos[id];
    }

    /**
     * @notice Devuelve los productos con ids en el rango [desdeId, hastaId]
     *         (incluidos). Los desactivados se incluyen con `activo == false`.
     */
    function listarProductos(uint256 desdeId, uint256 hastaId)
        external
        view
        returns (Producto[] memory)
    {
        if (hastaId > totalProductos) hastaId = totalProductos;
        if (desdeId == 0) desdeId = 1;
        if (desdeId > hastaId) return new Producto[](0);

        Producto[] memory lista = new Producto[](hastaId - desdeId + 1);
        for (uint256 i = desdeId; i <= hastaId; i++) {
            lista[i - desdeId] = _productos[i];
        }
        return lista;
    }

    /// @notice Saldo total (wei) que hay en el contrato ahora mismo.
    function saldoContrato() external view returns (uint256) {
        return address(this).balance;
    }

    // ══════════════════════════════ Privadas ═════════════════════════════

    /// @notice Valida el id y devuelve el producto como referencia de almacenamiento.
    function _productoValido(uint256 id) private view returns (Producto storage) {
        if (id == 0 || id > totalProductos) revert ProductoInexistente(id);
        return _productos[id];
    }
}
