// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/access/Ownable.sol";

/// @title AlmacenamientoDatos — Registro de datos clave → valor en la blockchain.
/// @notice Permite a cualquier cuenta guardar pares clave/valor con autoría y
///         sello de tiempo. Guardar de nuevo una clave activa actualiza su valor
///         (historial de cambios visible en los eventos). Las entradas se pueden
///         "eliminar" de forma lógica (borrado suave): dejan de consultarse pero
///         la cadena conserva la transacción original, como siempre en blockchain.
/// @dev    Las claves se indexan por su hash keccak256 para búsquedas en gas
///         constante. Cada patrón usa el orden "comprobaciones → efectos →
///         interacciones" y errores personalizados en lugar de `require`.
contract AlmacenamientoDatos is Ownable {
    // ══════════════════════════════ Errores ══════════════════════════════

    /// @notice La clave está vacía y no permite identificar la entrada.
    error ClaveVacia();

    /// @notice El valor está vacío y no se puede guardar.
    error ValorVacio();

    /// @notice El valor supera la longitud máxima admitida.
    /// @param longitud      Bytes reales del valor recibido.
    /// @param longitudMaxima Límite definido por `LONGITUD_MAXIMA_VALOR`.
    error ValorDemasiadoLargo(uint256 longitud, uint256 longitudMaxima);

    /// @notice No existe una entrada activa con ese identificador.
    /// @param id Identificador consultado (los ids válidos empiezan en 1).
    error EntradaInexistente(uint256 id);

    /// @notice Quien llama no tiene permiso para eliminar la entrada.
    /// @param quien Dirección que intentó eliminar.
    /// @param autor Autoría original de la entrada.
    error SinPermisoParaEliminar(address quien, address autor);

    // ═══════════════════════════════ Tipos ═══════════════════════════════

    /// @notice Registro de datos almacenado.
    /// @param id            Identificador único (empieza en 1).
    /// @param clave         Clave original con la que se guardó.
    /// @param valor         Contenido actual del registro.
    /// @param autor         Dirección que creó la entrada.
    /// @param creadoEn      Sello de tiempo de la creación (unix).
    /// @param actualizadoEn Sello de tiempo de la última actualización (unix).
    /// @param activa        `false` tras un borrado lógico.
    struct Entrada {
        uint256 id;
        string clave;
        string valor;
        address autor;
        uint64 creadoEn;
        uint64 actualizadoEn;
        bool activa;
    }

    // ═══════════════════════════════ Estado ══════════════════════════════

    /// @notice Número total de entradas creadas desde el despliegue (ids asignados).
    uint256 public totalEntradas;

    /// @notice Entradas actualmente activas (no borradas lógicamente).
    uint256 public entradasActivas;

    /// @notice Longitud máxima del valor admitida, como un mensaje corto.
    uint256 public constant LONGITUD_MAXIMA_VALOR = 280;

    /// @notice Veces que cada autor ha escrito (creaciones + actualizaciones).
    mapping(address => uint256) public escriturasPorAutor;

    mapping(uint256 => Entrada) private _porId;
    mapping(bytes32 => uint256) private _idPorClave; // keccak256(clave) → id
    mapping(address => uint256[]) private _idsPorAutor;
    uint256[] private _todosLosIds;

    // ═══════════════════════════════ Eventos ═════════════════════════════

    /// @notice Se creó una nueva entrada.
    event EntradaGuardada(uint256 indexed id, string clave, address indexed autor);

    /// @notice Se actualizó el valor de una entrada existente.
    event EntradaActualizada(uint256 indexed id, string valorNuevo, address autor);

    /// @notice Se eliminó (borrado lógico) una entrada.
    event EntradaEliminada(uint256 indexed id, address eliminadaPor);

    // ═════════════════════════════ Constructor ═══════════════════════════

    /// @notice Quien despliega se convierte en propietario del registro.
    constructor() Ownable(msg.sender) {}

    // ══════════════════════════════ Escritura ════════════════════════════

    /**
     * @notice Guarda `valor` bajo `clave`. Si la clave ya tiene una entrada
     *         activa, se actualiza su valor; si no, se crea una entrada nueva.
     * @return id Identificador de la entrada creada o actualizada.
     */
    function guardar(string calldata clave, string calldata valor) external returns (uint256 id) {
        if (bytes(clave).length == 0) revert ClaveVacia();
        if (bytes(valor).length == 0) revert ValorVacio();
        if (bytes(valor).length > LONGITUD_MAXIMA_VALOR) {
            revert ValorDemasiadoLargo(bytes(valor).length, LONGITUD_MAXIMA_VALOR);
        }

        bytes32 huellaClave = keccak256(bytes(clave));
        uint256 idExistente = _idPorClave[huellaClave];

        // Actualización: la clave ya existe y está activa.
        if (idExistente != 0 && _porId[idExistente].activa) {
            Entrada storage entrada = _porId[idExistente];
            entrada.valor = valor;
            entrada.actualizadoEn = uint64(block.timestamp);
            escriturasPorAutor[msg.sender] += 1;
            emit EntradaActualizada(idExistente, valor, msg.sender);
            return idExistente;
        }

        // Creación: nueva entrada con id incremental (empieza en 1).
        totalEntradas += 1;
        entradasActivas += 1;
        id = totalEntradas;

        _porId[id] = Entrada({
            id: id,
            clave: clave,
            valor: valor,
            autor: msg.sender,
            creadoEn: uint64(block.timestamp),
            actualizadoEn: uint64(block.timestamp),
            activa: true
        });
        _idPorClave[huellaClave] = id;
        _idsPorAutor[msg.sender].push(id);
        _todosLosIds.push(id);
        escriturasPorAutor[msg.sender] += 1;

        emit EntradaGuardada(id, clave, msg.sender);
    }

    /**
     * @notice Elimina de forma lógica la entrada `id`. Solo su autor o el
     *         propietario del contrato pueden hacerlo.
     */
    function eliminar(uint256 id) external {
        Entrada storage entrada = _porId[id];
        if (!entrada.activa) revert EntradaInexistente(id);
        if (msg.sender != entrada.autor && msg.sender != owner()) {
            revert SinPermisoParaEliminar(msg.sender, entrada.autor);
        }

        entrada.activa = false;
        entradasActivas -= 1;
        emit EntradaEliminada(id, msg.sender);
    }

    // ═══════════════════════════════ Lectura ═════════════════════════════

    /**
     * @notice Devuelve la entrada activa con identificador `id`.
     */
    function obtener(uint256 id) external view returns (Entrada memory) {
        if (id == 0 || id > totalEntradas || !_porId[id].activa) {
            revert EntradaInexistente(id);
        }
        return _porId[id];
    }

    /**
     * @notice Devuelve la entrada activa asociada a `clave`.
     */
    function buscarPorClave(string calldata clave) external view returns (Entrada memory) {
        uint256 id = _idPorClave[keccak256(bytes(clave))];
        if (id == 0 || !_porId[id].activa) revert EntradaInexistente(0);
        return _porId[id];
    }

    /**
     * @notice Página de entradas creadas por `autor`, sobre su lista completa.
     * @param indice   Posición inicial (0 = primera).
     * @param cantidad Máximo de entradas a devolver en la página.
     * @dev    Puede incluir entradas borradas lógicamente (`activa == false`).
     */
    function entradasDe(address autor, uint256 indice, uint256 cantidad)
        external
        view
        returns (Entrada[] memory)
    {
        return _pagina(_idsPorAutor[autor], indice, cantidad);
    }

    /**
     * @notice Página de entradas de todo el registro, ordenadas por id.
     * @param indice   Posición inicial (0 = primera).
     * @param cantidad Máximo de entradas a devolver en la página.
     * @dev    Puede incluir entradas borradas lógicamente (`activa == false`).
     */
    function listar(uint256 indice, uint256 cantidad) external view returns (Entrada[] memory) {
        return _pagina(_todosLosIds, indice, cantidad);
    }

    /// @notice Devuelve los ids [desde, hasta] del array interno paginado.
    function _pagina(uint256[] storage ids, uint256 indice, uint256 cantidad)
        private
        view
        returns (Entrada[] memory)
    {
        uint256 total = ids.length;
        if (indice >= total) return new Entrada[](0);

        uint256 fin = indice + cantidad;
        if (fin > total) fin = total;

        Entrada[] memory pagina = new Entrada[](fin - indice);
        for (uint256 i = indice; i < fin; i++) {
            pagina[i - indice] = _porId[ids[i]];
        }
        return pagina;
    }
}
