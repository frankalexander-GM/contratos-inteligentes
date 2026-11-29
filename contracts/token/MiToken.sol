// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/token/ERC20/extensions/ERC20Burnable.sol";
import "@openzeppelin/contracts/access/Ownable.sol";

/// @title MiToken — Token ERC-20 con emisión limitada y quema de tokens.
/// @notice ERC-20 avanzado: el propietario (quien despliega el contrato) puede
///         emitir nuevos tokens sin superar nunca un suministro máximo fijo, y
///         cualquier usuario puede quemar tokens de su propia propiedad.
/// @dev    Hereda de OpenZeppelin Contracts v5: ERC20, ERC20Burnable y Ownable.
///         Los errores personalizados (`error`) ahorran gas frente a `require`
///         y facilitan la depuración en el cliente.
contract MiToken is ERC20, ERC20Burnable, Ownable {
    // ══════════════════════════════ Errores ══════════════════════════════

    /// @notice La emisión solicitada superaría el suministro máximo fijado.
    /// @param suministroActual Tokens en circulación en este momento.
    /// @param cantidad Tokens que se intentarían añadir.
    /// @param suministroMaximo Techo absoluto de emisión del despliegue.
    error LimiteSuministroExcedido(uint256 suministroActual, uint256 cantidad, uint256 suministroMaximo);

    // ═══════════════════════════════ Estado ══════════════════════════════

    /// @notice Cantidad máxima de tokens que pueden existir (con 18 decimales).
    uint256 public immutable suministroMaximo;

    // ═══════════════════════════════ Eventos ═════════════════════════════

    /// @notice Se acuñaron `cantidad` tokens hacia `destino`.
    event TokensEmitidos(address indexed destino, uint256 cantidad, address emitidoPor);

    /// @notice Se quemaron `cantidad` tokens de la cuenta `cuenta`.
    event TokensQuemados(address indexed cuenta, uint256 cantidad);

    // ═════════════════════════════ Constructor ═══════════════════════════

    /**
     * @notice Despliega el token y acuña el suministro inicial para quien lo despliega.
     * @param nombre            Nombre legible del token, p. ej. `"Mi Token"`.
     * @param simbolo           Símbolo del token, p. ej. `"MTK"`.
     * @param suministroInicial Tokens acuñados al desplegar (con 18 decimales).
     * @param _suministroMaximo Techo absoluto de emisión (con 18 decimales).
     */
    constructor(
        string memory nombre,
        string memory simbolo,
        uint256 suministroInicial,
        uint256 _suministroMaximo
    ) ERC20(nombre, simbolo) Ownable(msg.sender) {
        if (suministroInicial > _suministroMaximo) {
            revert LimiteSuministroExcedido(0, suministroInicial, _suministroMaximo);
        }
        suministroMaximo = _suministroMaximo;
        _mint(msg.sender, suministroInicial);
        emit TokensEmitidos(msg.sender, suministroInicial, msg.sender);
    }

    // ══════════════════════════════ Escritura ════════════════════════════

    /**
     * @notice Acuña `cantidad` tokens hacia `destino` (solo el propietario).
     * @dev    Revierte si con la nueva emisión se superaría `suministroMaximo`.
     */
    function emitir(address destino, uint256 cantidad) external onlyOwner {
        uint256 suministroResultante = totalSupply() + cantidad;
        if (suministroResultante > suministroMaximo) {
            revert LimiteSuministroExcedido(totalSupply(), cantidad, suministroMaximo);
        }
        _mint(destino, cantidad);
        emit TokensEmitidos(destino, cantidad, msg.sender);
    }

    /**
     * @notice Quema `cantidad` tokens de la cuenta que llama.
     * @dev    Reutiliza la lógica auditada de `ERC20Burnable.burn`.
     */
    function quemar(uint256 cantidad) external {
        burn(cantidad);
        emit TokensQuemados(msg.sender, cantidad);
    }

    /**
     * @notice Quema `cantidad` tokens de `cuenta` usando la aprobación previa
     *         que `cuenta` haya dado a quien llama (`approve`).
     */
    function quemarDesde(address cuenta, uint256 cantidad) external {
        burnFrom(cuenta, cantidad);
        emit TokensQuemados(cuenta, cantidad);
    }
}
