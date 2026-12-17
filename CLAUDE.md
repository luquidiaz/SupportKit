# SupportKit

Aplica el `CLAUDE.md` de la raíz del workspace (proceso, git, convenciones).

## Qué es

Paquete Swift con **el** acceso al soporte central (`https://soporte.fichai.com`, repo
`~/ld-coding/support`) para todas las apps iOS de Lucas: las del portfolio Endurance (sin
cuentas, clave pública por app) y las que tienen cuentas (WIP, el backend de la app pide el
enlace). iOS 17+, swift-tools 6.0, Swift 6 estricto, **sin dependencias** (no importa
RevenueCat ni Firebase: el `purchaserID` lo pasa la app).

El contrato con el backend está en `~/ld-coding/support/docs/spec.md`. Si cambia un endpoint,
actualizar `SupportAPIClient`/`SupportSessionRequest` y los tests en el mismo cambio.

## API

- `SupportKit.configure(appSlug:publicKey:...)` (anónimo) / `configure(appSlug:urlProvider:unreadProvider:)` (cuentas),
  `setPurchaser(id:entitlements:)`, `unreadCount()`.
- `.supportSheet(isPresented:)`, `SupportButton`, `SupportRow`, `SupportView`.
- Lógica sin UI y testeable: `SupportService` (arma el link y valida el host), `SupportAPIClient`,
  `DeviceIdentity` (+ `KeychainDeviceIDStore`), `SupportNavigationPolicy`, `SupportViewModel`.

## Reglas

- Soporte siempre a **pantalla completa** (`fullScreenCover`), con barra propia y X sin cápsulas glass
  (decisión de Lucas, igual que el paywall). Nada de sheets chicas ni `toolbar`.
- El enlace es de **un solo uso**: se pide de nuevo cada vez que se abre y en cada reintento. Nunca se cachea.
- Un enlace que no sea `https` en `soporte.fichai.com` se rechaza (`untrustedURL`) antes de cargarse.
- La web view es no persistente y navega solo dentro del host de soporte; lo demás sale a Safari/Mail.
- Sin `accessibilityIdentifier` en un contenedor con botones adentro: pisa el de los hijos (rompió un UI test).
- Un string nuevo va en los 18 idiomas de `Resources/Localizable.xcstrings` (en, es, es-AR, es-MX, pt-BR, de, fr,
  it, ja, ko, zh-Hans, zh-Hant, tr, id, pl, vi, nl, sv) y en `LocalizationTests`. es-AR con voseo.
- Nunca claves reales en el repo (el Example usa variables de entorno).

## Cómo validar

`swift build` no anda (solo iOS, usa UIKit). Con un simulador propio (`xcrun simctl create`, y borrarlo al terminar):

```sh
xcodebuild -scheme SupportKit -destination 'generic/platform=iOS Simulator' build
xcodebuild test -scheme SupportKit -destination 'platform=iOS Simulator,id=<udid>'
# Keychain real + UI tests (necesitan una app host)
xcodebuild test -project Example/SupportExample.xcodeproj -scheme SupportExample \
  -destination 'platform=iOS Simulator,id=<udid>'
```

`Example/SupportExample.xcodeproj` sale de `Example/project.yml` (`xcodegen generate`).

## Publicar versiones

Semver, tag anotado sobre `main` después de build y tests (`git tag -a 0.1.1 -m "..." && git push origin 0.1.1`).
Los tags son inmutables: si salió mal, se publica el siguiente patch. Cada versión va en `CHANGELOG.md` y en un
GitHub release. Las apps fijan la versión exacta. Antes de cambiar la API pública, buscar quién la usa
(`grep -rl SupportKit ~/ld-coding/enduranceapptitude/*/*.xcodeproj`) y avisar.
