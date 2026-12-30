# Sports Hub — Backend Rails

Sports Hub es una aplicación web full-stack para administrar complejos deportivos y reservar canchas. Este repositorio contiene el backend Rails: centraliza persistencia, API REST, autenticación y autorización, disponibilidad, reservas, tarifas, pagos y créditos, además del backoffice de administración y recepción.

El frontend React consume la API REST y ofrece la experiencia de reserva para clientes. El backend también incluye una interfaz Rails tradicional para operación interna. Las capacidades backend-only, como reprogramaciones y créditos, se indican explícitamente cuando todavía no tienen interfaz React.

## Responsabilidades del backend

- Persistencia mediante Active Record y SQLite.
- API REST versionada en `/api/v1` para el frontend React.
- Autenticación JWT Bearer para la API y sesión Rails para el backoffice.
- Roles `admin`, `reception` y `client`, con reglas de acceso por complejo.
- Gestión de complejos, canchas, franjas horarias y disponibilidad; catálogo de deportes consultable por API.
- Tarifas dinámicas por día, horario y esquema de precios.
- Creación, consulta, modificación y cancelación de reservas.
- Seña del 30%, saldo restante, historial de pagos e integridad económica.
- Cobros administrativos, dashboard operativo, usuarios y trazabilidad.
- Reprogramación de reservas pagadas y créditos a favor, disponibles en backend.

## Funcionalidades implementadas

### Configuración y catálogo

- Complejos deportivos con dirección, ciudad, teléfono, foto de portada y esquema tarifario por defecto.
- Canchas con deporte, superficie, estado activo, precio base, esquema personalizado o heredado.
- Catálogo de deportes consultable por API. No existe CRUD administrativo de deportes.
- Franjas horarias por cancha y día de semana.
- Esquemas de precios con reglas por día y rango horario.
- Cálculo de precio según precio base, duración y multiplicador aplicable.
- Disponibilidad por fecha/hora y prevención de solapamientos.

### Reservas y operación

- Registro y autenticación de clientes.
- API REST con JWT para clientes.
- Creación de reservas propias desde la API.
- Consulta de reservas propias y detalle.
- Modificación y cancelación desde el backoffice.
- Cancelación de reservas propias desde la API.
- Reservas walk-in/contacto sin usuario registrado desde recepción.
- Dashboard operativo con fecha, complejo, KPIs, reservas en curso, próximos turnos, estado de canchas y agenda diaria.
- Gestión de usuarios, activación/desactivación y asignación de recepción a complejo.
- Trazabilidad de creación, modificación y cancelación de reservas.

### Pagos y créditos

- Seña obligatoria calculada como 30% del total.
- Registro de seña simulada académica.
- Cobro administrativo del saldo restante por medio admitido.
- Historial de pagos asociado a cada reserva.
- Pagos inmutables mediante callbacks y triggers SQLite.
- Estados de reserva `pending`, `confirmed`, `cancelled`.
- Estados de pago `unpaid`, `partially_paid`, `paid`.
- Reprogramación backend de reservas completamente pagadas.
- Crédito a favor `available`/`used`.

No se presenta aquí una interfaz React para reprogramación/crédito porque la funcionalidad backend todavía no cuenta con interfaz React.

## Arquitectura

### Separación real

- **API REST para React:** `app/controllers/api/v1`, endpoint base `/api/v1`, JSON y JWT Bearer.
- **Backoffice Rails:** `app/controllers/admin`, `app/controllers/sessions_controller.rb`, vistas ERB/Turbo/Stimulus y sesión Rails.
- **Modelos y persistencia:** `app/models`, Active Record, SQLite y migraciones en `db/migrate`.
- **Servicios de negocio:** `app/services/reservations` para cancelación, cobro del saldo, reprogramación, concurrencia y transacciones inmediatas.
- **Autenticación:** `app/services/json_web_token.rb`, `Api::V1::BaseController`, `SessionsController`.
- **Autorización:** roles y métodos de acceso en `User`, `Admin::BaseController`, filtros de controladores y scopes por complejo.

### Carpetas principales

```text
app/
├── controllers/
│   ├── admin/                 # Dashboard, complejos, canchas, precios, reservas, usuarios
│   ├── api/v1/                # Autenticación, catálogo, reservas, depósitos
│   ├── sessions_controller.rb # Login/logout del backoffice
│   └── application_controller.rb
├── models/                    # Usuarios, complejos, canchas, deportes, tarifas, reservas, pagos, créditos
├── services/
│   ├── json_web_token.rb
│   ├── payment_gateway/mock.rb
│   └── reservations/          # Cancelación, cobro, reprogramación, concurrencia
└── views/
    ├── admin/
    └── api/v1/

config/
├── routes.rb
├── initializers/cors.rb
└── environments/

db/
├── migrate/
├── schema.rb
└── seeds.rb

test/
├── controllers/
├── integration/
├── models/
└── mailers/
```

La estructura anterior refleja carpetas reales del proyecto. No hay módulos adicionales inventados.

## Roles y permisos

Los permisos se verificaron en controladores, filtros, scopes y tests de roles.

| Rol | Permisos implementados | Limitaciones |
|---|---|---|
| **Admin** | Administración global; complejos, canchas, tarifas, reglas, usuarios, reservas y dashboard. Acceso a reservas de todos los complejos. Acceso a información económica global y historial completo de pagos. Puede cancelar fuera de plazo con override explícito y motivo. | No puede quitarse su propio rol admin. No puede desactivar otra cuenta admin. No existe CRUD administrativo de deportes. |
| **Reception** | Operaciones del complejo asignado: dashboard, listado/detalle de reservas, creación/modificación/cancelación, cobro de saldo pendiente y reprogramación backend. Puede cancelar dentro de las 24 horas sin override; fuera del plazo puede operar con excepción y trazabilidad. | Requiere complejo asignado. Solo accede a su complejo. No accede a configuración global, precios, turnos, usuarios ni recaudación global. JSON de recepción omite historial completo de pagos. |
| **Client** | Registro/login API, consulta de catálogo, reservas propias, consulta/detalle/cancelación propia y simulación académica de seña sobre reserva propia. | No accede al backoffice. La API exige rol client para reservas y depósitos. No puede modificar reservas ajenas. |

La recepción puede operar reservas dentro de su complejo, pero `Admin::BaseController` exige admin para controladores de configuración. `Admin::ReservationsController`, `Admin::DashboardController` y `Admin::CourtsController#index` omiten ese filtro para permitir operaciones permitidas a recepción.

## Reglas de negocio

### Modificación y cancelación

- El cliente API solo puede cancelar su reserva propia.
- El límite normal de cancelación del cliente es **24 horas** antes del inicio.
- La recepción puede cancelar dentro de las 24 horas de su complejo sin override ni motivo.
- La recepción tiene excepción operativa fuera del plazo dentro de su complejo, con trazabilidad de override.
- Admin puede cancelar fuera de plazo únicamente con `override_deadline` y motivo.
- Una reserva completamente pagada no se cancela normalmente; solo puede cancelarse mediante reprogramación.
- La modificación de cancha, fecha u horario está bloqueada cuando la reserva está completamente pagada.
- Una reserva parcialmente pagada conserva la seña registrada y no puede reducir el total por debajo de esa seña.
- Las reservas canceladas no participan en disponibilidad ni solapamiento.

### Seña, saldo y pagos

- La seña requerida es 30% del total.
- El saldo restante se calcula como total menos seña, pagos restantes y crédito aplicado.
- Una reserva parcialmente pagada tiene seña registrada y saldo pendiente.
- El cobro administrativo del saldo convierte la reserva a `paid`.
- Los pagos registrados son inmutables; callbacks y triggers SQLite impiden update/delete.
- El historial de pagos conserva importe, tipo, medio, fecha, notas y usuario que cobró.
- El backoffice registra cobros administrativos mediante medios admitidos; eso no significa procesamiento externo.

### Cancelación y reprogramación

- La seña queda retenida por el complejo.
- Las reservas parcialmente pagadas no generan devolución ni crédito.
- La reprogramación de una reserva completamente pagada puede generar crédito a favor por el importe que corresponda, conservando la seña original.
- El crédito se aplica a una nueva reserva bajo las condiciones establecidas por el sistema.
- No existe devolución de dinero.
- La reprogramación exige reserva completamente pagada, propietario client, actor staff con acceso al complejo, nuevo turno del mismo valor y medio de pago válido.
- La nueva reserva conserva la seña original como depósito obligatorio y registra un nuevo pago de seña.
- El importe pagado restante se transforma en crédito.

### Integridad

- El modelo valida solapamiento por cancha/fecha/rango.
- Migración SQLite agrega triggers de insert/update para impedir solapamientos incluso bajo concurrencia.
- Las operaciones económicas críticas usan transacciones inmediatas y retry ante conflictos.
- Los pagos tienen triggers de inmutabilidad.
- El crédito tiene una única relación por reserva origen y una única reserva destino.

## Reprogramaciones y créditos

`Reservations::RescheduleService` recibe la reserva original, actor, cancha destino, fecha, horario, usuario destino opcional, medio de pago y notas.

El servicio:

1. Valida actor staff, acceso al complejo, reserva pagada, propietario client y ausencia de crédito previo.
2. Calcula crédito como `total_paid_amount - recorded_deposit_amount`.
3. Valida que el nuevo turno tenga exactamente el mismo valor.
4. Crea la nueva reserva pagada y vinculada mediante `reprogrammed_from_reservation`.
5. Conserva la seña original como depósito de la nueva reserva y registra Payment de seña.
6. Crea `ReservationCredit` con estado `available`.
7. Inmediatamente lo cambia a `used`, vinculándolo a la nueva reserva.
8. Cancela la reserva original mediante reprogramación.

La reserva original tiene `origin_credit`; la nueva reserva tiene `destination_credit`. `ReservationCredit` pertenece al cliente, referencia reserva origen, reserva destino opcional, importe, estado, fechas y usuarios generador/usador.

- `available`: crédito generado, todavía no aplicado.
- `used`: crédito aplicado a una reserva destino, con `destination_reservation`, `used_at` y `used_by_user`.

En la implementación actual, `RescheduleService` crea el crédito y lo consume en la misma transacción para aplicar el importe a la nueva reserva. El crédito utilizado se refleja en `destination_reservation.applied_credit_amount`.

Esta funcionalidad está disponible en backend, incluyendo endpoint administrativo JSON `POST /admin/reservations/:id/reschedule`, pero todavía no cuenta con interfaz React.

## API REST e integración con React

- Base URL local: `http://localhost:3000/api/v1`.
- Contrato completo: [API_CONTRACT.md](https://github.com/lautaro0811-sketch/sports-hub/blob/feature/reservation-integrity-and-rescheduling/API_CONTRACT.md).
- Frontend React: [sports-hub-frontend](https://github.com/lautaro0811-sketch/sports-hub-frontend).
- La integración prevista usa `VITE_API_URL` del frontend para apuntar al backend.
- API: `Authorization: Bearer <jwt>`.
- Backoffice: sesión Rails mediante cookie.
- JWT HS256 firmado con `Rails.application.secret_key_base`.
- Tokens API expiran a 24 horas.
- El payload incluye `user_id`, `token_version` y `exp`.
- La autenticación valida cuenta activa y coincidencia de `token_version`.
- Desactivar usuario incrementa `token_version`, invalidando tokens anteriores.
- Login y registro generan token; `/auth/me` valida el usuario actual.
- Registro API fuerza `role: client` y descarta `role/sports_complex_id` enviados.

CORS permite `/api/*` desde localhost 5173/3000/4173, el frontend Vercel configurado y `FRONTEND_URL`. Métodos permitidos: GET, POST, PUT, PATCH, DELETE, OPTIONS, HEAD. Headers cualquiera y exposición de Authorization.

El frontend React consume la API para catálogo, reservas propias, autenticación y simulación académica. El backoffice Rails no es la interfaz React.

## Pagos y limitaciones académicas

- La simulación de seña es académica.
- `POST /api/v1/deposits/simulate` funciona en development/test y devuelve 403 en producción.
- `POST /api/v1/deposits/create` genera una preferencia mediante `PaymentGateway::Mock`; no procesa dinero real.
- `POST /api/v1/deposits/webhook` requiere `DEPOSIT_WEBHOOK_SECRET` y `X-Webhook-Secret`.
- El webhook está deshabilitado en producción y no debe invocarse desde React.
- No existe integración real con Mercado Pago ni otra pasarela.
- El medio `mercado_pago` existe como valor de registro/simulación, no como integración externa.
- El backoffice permite registrar cobros de saldo mediante efectivo, transferencia, tarjeta débito, tarjeta crédito o Mercado Pago según el sistema. Registrar un cobro administrativo no procesa una pasarela externa.
- No existe devolución de dinero.

## Tecnologías

Versiones verificadas:

- Ruby proyecto: 3.4.13 (`.ruby-version`); entorno ejecutado: 3.4.10.
- Ruby on Rails: Gemfile `~> 8.1.3`, `>= 8.1.3.1`; lock 8.1.4.1.
- SQLite3: gem lock 2.12.0.
- Puma: 8.2.1.
- JWT: 3.6.0.
- bcrypt: 3.1.22.
- rack-cors: 3.0.0.
- Active Storage, incluido en Rails.
- Turbo Rails: 0.2.23.
- Stimulus Rails: 1.3.4.
- Minitest: 6.0.6.
- RuboCop Rails Omakase: rubocop 1.90.0.
- Brakeman: 8.1.1.
- Pagy 9.
- Jbuilder.
- Propshaft/Importmap.

No se documentan herramientas ausentes.

## Instalación y ejecución

### Requisitos

- Ruby compatible con `.ruby-version` (`ruby-3.4.13` recomendado).
- Bundler 2.6.9.
- SQLite3.
- Bundler instalado.

### Clonado

```bash
git clone https://github.com/lautaro0811-sketch/sports-hub.git
cd sports-hub
```

El repositorio esperado es `lautaro0811-sketch/sports-hub`; la rama de trabajo esperada es `feature/reservation-integrity-and-rescheduling`.

### Dependencias y base

```bash
bundle install
bin/rails db:prepare
bin/rails db:seed
```

`db:prepare` crea/prepara la base configurada y ejecuta migraciones. `db:seed` carga usuarios demo, complejos, deportes, canchas, tarifas, franjas y reservas de prueba. Los seeds destruyen datos previos al cargar.

### Servidor

```bash
bin/rails server
```

API: `http://localhost:3000/api/v1`

Backoffice: `http://localhost:3000/login`

### Tests y calidad

```bash
bin/rails test
bundle exec rubocop
bundle exec brakeman --no-pager --summary
```

Resultados ejecutados durante esta actualización:

- `bin/rails test`: 174 tests, 1057 assertions, 0 failures, 0 errors, 0 skips.
- `bundle exec rubocop`: 120 archivos inspeccionados, 0 offenses.
- `bundle exec brakeman --no-pager --summary`: 0 security warnings, 0 errors.

Estos resultados corresponden al estado ejecutado; no implican cobertura total ni ausencia absoluta futura de errores.

## Variables de entorno

No incluir valores reales de secretos.

- `SECRET_KEY_BASE`: clave de Rails usada por `Rails.application.secret_key_base`. Rails puede usar credentials/master key; para producción debe configurarse una clave segura.
- `JWT_SECRET`: no se usa en la implementación actual. JWT usa `Rails.application.secret_key_base`.
- `DEPOSIT_WEBHOOK_SECRET`: secreto esperado por `/api/v1/deposits/webhook` en header `X-Webhook-Secret`. Sin secreto, webhook devuelve 403.
- `FRONTEND_URL`: origen CORS adicional.
- `VITE_API_URL`: variable del frontend React, prevista para apuntar al backend. El código frontend no se inspeccionó por la restricción de trabajar exclusivamente en el backend; el uso exacto no pudo verificarse en esta tarea.
- `ENABLE_MOCK_PAYMENTS`: el código permite habilitar mock fuera de production si el entorno no es development/test; la simulación ya está habilitada en development/test.
- `RAILS_MAX_THREADS`: pool/threads Puma.
- `PORT`: puerto Puma.
- `RAILS_LOG_LEVEL`: nivel de log producción.
- `SOLID_QUEUE_IN_PUMA`: activa plugin Solid Queue.
- `PIDFILE`: archivo PID Puma.
- `JOB_CONCURRENCY`: concurrencia queue.yml.
- `CI`: eager load test.
- `WEB_CONCURRENCY`: comentario Puma; no se usa directamente en `config/puma.rb`.

`DJANGO_SECRET_KEY` pertenece a otro proyecto y no se incluye.

Variables demo: los seeds contienen credenciales demostrativas, pero no existen variables de entorno para usuarios demo. Las credenciales actuales están en `db/seeds.rb`.

## Seeds y cuentas demo

`db/seeds.rb` crea:

- Admin `admin@sportshub.com` / `admin123`.
- Recepción `recepcion@sportshub.com` / `recepcion123`, asignada a Complejo Deportivo Central.
- Clientes demo con password `cliente123`.

Las credenciales de seed son demostrativas. No usar en producción.

## Capturas

Las siguientes capturas corresponden a pantallas reales del backoffice Rails.

### Dashboard operativo

![Dashboard operativo del backoffice](docs/screenshots/backoffice/dashboard-operativo.png)

*Vista diaria con filtros por complejo y estado, KPIs, disponibilidad de canchas y agenda de reservas.*

### Gestión de complejos

![Listado de complejos deportivos](docs/screenshots/backoffice/complejos.png)

*Administración de complejos, búsqueda, filtro por ciudad, tarifas predeterminadas y accesos a canchas.*

### Gestión de canchas

![Listado de canchas deportivas](docs/screenshots/backoffice/canchas.png)

*Catálogo de canchas con complejo, deporte, precio base, esquema tarifario, estado y administración de turnos.*

### Esquemas tarifarios

![Configuración de reglas tarifarias](docs/screenshots/backoffice/esquemas-tarifarios.png)

*Creación de reglas por días, rango horario y multiplicador, con resumen de reglas configuradas por día.*

### Consulta de reservas

![Listado filtrado de reservas](docs/screenshots/backoffice/reservas.png)

*Consulta administrativa de reservas con filtros por complejo, estado y fecha, además de detalle y edición.*

## Repositorios relacionados

- Backend Rails: [lautaro0811-sketch/sports-hub](https://github.com/lautaro0811-sketch/sports-hub). Persistencia, API, autenticación/autorización, reglas de negocio, backoffice y servicios.
- Frontend React: [lautaro0811-sketch/sports-hub-frontend](https://github.com/lautaro0811-sketch/sports-hub-frontend). Experiencia React para clientes y consumo de API.
- Contrato API: [API_CONTRACT.md](https://github.com/lautaro0811-sketch/sports-hub/blob/feature/reservation-integrity-and-rescheduling/API_CONTRACT.md) en la rama esperada.
