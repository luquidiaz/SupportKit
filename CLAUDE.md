# SupportKit

Aplica el `CLAUDE.md` de la raíz del workspace (proceso, git, convenciones).

## Qué es

Paquete Swift con **el** acceso al soporte central (API `https://api.soporte.fichai.com`, repo
`~/ld-coding/support`) para todas las apps iOS de Lucas: las del portfolio Endurance (sin
cuentas, clave pública por app) y las que tienen cuentas (WIP, el backend de la app da la sesión).
Desde 0.2.0 es **SwiftUI nativo, sin web view**: hub tipo Ajustes, composer en sheet, hilos tipo
Mensajes, ideas con votos. iOS 17+, swift-tools 6.0, Swift 6 estricto, **sin dependencias** (no
importa RevenueCat ni Firebase: el `purchaserID` lo pasa la app).

El contrato con el backend está en `~/ld-coding/support/docs/spec.md` y en los handlers de
`support-api/api/controllers/reporter.go` y `roadmap.go`. Si cambia un endpoint, actualizar
`Networking/` (DTOs tolerantes en `APIModels.swift`) y `NetworkTests` en el mismo cambio.

## API

- Configuración: `SupportKit.configure(appSlug:publicKey:...)` (anónimo), `configure(appSlug:sessionTokenProvider:)`
  (cuentas) y `configure(appSlug:urlProvider:)` (cuentas, link 0.1 que se canjea). Además `setPurchaser`, `tint`
  y `unreadCount()`.
- Pantallas: `SupportRow`, `SupportToolbarButton`, `SupportButton`, `SupportView`/`SupportHubView`,
  `.supportSheet(isPresented:)` y `.supportSheet(item:)`.
- Acceso rápido: `SupportKit.present(_:)`, `.supportShakeToReport()`, `.supportReplyBanner()`,
  `registerQuickActions()` y `handle(shortcutItem:)`.
- 0.3:
  - Push: `enablePushNotifications()`, `registerPushToken(_:)`, `handleNotification(_:)`, `presentationOptions(for:)` y
    `pushEnvironment` (`Push/SupportPush.swift`). El permiso se pide después de un ticket, una respuesta o un voto, nunca al abrir.
  - `.supportWhatsNew()` (`WhatsNew/`) y `SupportHelpfulCard` (feedback opcional) + `recordSuccessMoment()` (pide la reseña a Apple) (`Helpful/`). Eventos para analytics
    en `SupportKit.onEvent`.
- Capas:
  - `Networking/`: `HTTPTransport`, `SessionAuthenticator` (sesión `sps_` en Keychain) y `SupportAPI`, detrás del
    protocolo `SupportBackend`.
  - `ViewModels/`: `@Observable`, con tests que usan un backend falso.
  - `State/SupportCenter`: el badge y el banner.
  - `Demo/DemoBackend`: backend en memoria detrás de `@_spi(Demo)`, para previews, el Example y los UI tests.

## Reglas

- Look de iOS: listas inset grouped, títulos grandes, SF Symbols, fuentes de sistema y el tint de la app.
  El hub y los hilos van en sheet con detent `.large`; el composer va en sheet. Nada de web view.
- Dentro de un `Button` en una `List`, los estilos jerárquicos (`.primary`, `.secondary`, `.tertiary`) se pintan
  con el tint. Usar `Color.primary`, `Color.secondary` y `Color(uiColor: .tertiaryLabel)`.
- Un endpoint nuevo tiene que andar contra un servidor viejo: 404 → fallback o se esconde la sección, sin
  pantalla de error.
- La sesión anónima vive en el Keychain (`ThisDeviceOnly`). Se renueva si cambia la huella del cuerpo (purchaser,
  build, idioma) y ante un 401 se reintenta una vez.
- Un link que no sea `https` en `soporte.fichai.com` se rechaza (`untrustedURL`) antes de canjearse.
- No se crean tickets reales en las pruebas contra prod: solo lecturas (hub, ideas, unread).
- Sin `accessibilityIdentifier` en un contenedor con botones adentro: pisa el de los hijos (rompió un UI test).
- Un string nuevo va en los 18 idiomas de `Resources/Localizable.xcstrings` (en, es, es-AR, es-MX, pt-BR, de, fr,
  it, ja, ko, zh-Hans, zh-Hant, tr, id, pl, vi, nl, sv) y en `LocalizationTests`. es-AR con voseo.
- Nunca claves reales en el repo (el Example usa el demo o variables de entorno).
- Guideline 5.6.1: la reseña se pide directo con la API de Apple desde `recordSuccessMoment()`, sin pregunta propia antes.
  `SupportHelpfulCard` es solo feedback ("Contanos qué te parece"): sin botón de rating ni ruta a la reseña, y sus strings
  nunca hablan de reseñas, calificaciones ni estrellas (`LocalizationTests` lo chequea en los 18 idiomas).
- Un cambio en el payload de push (`support-api/api/services/push.go`) se refleja en `SupportPushPayload` y en `PushTests`.

## Cómo validar

`swift build` no anda (solo iOS, usa UIKit). Con un simulador propio (`xcrun simctl create`, y borrarlo al terminar):

```sh
xcodebuild -scheme SupportKit -destination 'generic/platform=iOS Simulator' build
xcodebuild test -scheme SupportKit -destination 'platform=iOS Simulator,id=<udid>'
# Keychain real + UI tests (necesitan una app host)
xcodebuild test -project Example/SupportExample.xcodeproj -scheme SupportExample \
  -destination 'platform=iOS Simulator,id=<udid>'
```

`Example/SupportExample.xcodeproj` sale de `Example/project.yml` (`xcodegen generate`). Para ver una pantalla sin
tocar: `SIMCTL_CHILD_SUPPORT_EXAMPLE_OPEN=hub xcrun simctl launch <udid> com.example.SupportExample` y
`xcrun simctl io <udid> screenshot`. Un build a la vez (la Mac recalienta).

## Publicar versiones

Semver, tag anotado sobre `main` después de build y tests (`git tag -a 0.1.1 -m "..." && git push origin 0.1.1`).
Los tags son inmutables: si salió mal, se publica el siguiente patch. Cada versión va en `CHANGELOG.md` y en un
GitHub release. Las apps fijan la versión exacta. Antes de cambiar la API pública, buscar quién la usa
(`grep -rl SupportKit ~/ld-coding/enduranceapptitude/*/*.xcodeproj`) y avisar.
