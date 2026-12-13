# Penthouse · Acceso rápido

Páginas estáticas (GitHub Pages) + base de datos (Supabase). El Golden Ticket es una promo gancho: el sistema solo registra, escanea y anota quién ganó el sorteo.

## Entrar
`panel.html` es la puerta de entrada de todo el equipo: usuario + PIN de 6 dígitos.

| Rol | Qué ve |
|---|---|
| **Admin** | Todo lo de gerente + Equipo (altas, bajas, PIN) + Bitácora |
| **Gerente** | Puerta, reporte por RP, correcciones después del corte, sorteo |
| **Hostess** | Puerta: escanear y ver la lista de hoy (solo lectura) |
| **RP** | Solo lo suyo: su link y QR, cuántos registró, cuántos entraron, sus nombres (sin WhatsApp) |

Los permisos se validan en la base de datos, no escondiendo botones. El superusuario es el dueño del proyecto de Supabase.

## Otros archivos
`index.html` registro del invitado (`?rp=usuario` lo pone a nombre del RP) · `puerta.html` · `reporte.html` · `rifa.html` · `config.js` (URL y llave pública de Supabase) · `instalar-roles.sql` (esquema de la base de datos).
