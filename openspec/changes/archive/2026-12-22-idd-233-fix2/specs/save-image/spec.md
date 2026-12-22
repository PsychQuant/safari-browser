## MODIFIED Requirements

### Requirement: URL requests include Referer and Safari User-Agent, drop Referer on cross-origin redirect

When the subcommand downloads via URLSession (the default, non-`--with-cookies` path), it SHALL derive the `Referer` request header from the resolved document's URL (`document.URL`, read in the same script as the element, as the User-Agent is, so that both belong to the page the element was found in) under the `strict-origin-when-cross-origin` policy that Safari applies by default (#336): for a same-origin resource, the document URL without its fragment; for a cross-origin resource, the document's origin only (`scheme://host[:port]/`); for an `https` document requesting a non-`https` resource, no `Referer`. The `Referer` SHALL NEVER carry the document URL's fragment, user name or password. A document URL that is not `http` or `https` SHALL produce no `Referer`. It SHALL set the `User-Agent` request header to the Safari User-Agent string (obtained once per invocation via `navigator.userAgent` JavaScript evaluation).

The subcommand SHALL follow HTTP redirects by default. When a redirect is cross-origin (differing scheme, host, or port), the subcommand SHALL drop the `Referer` header from the redirected request. When a redirect is same-origin, the subcommand SHALL send the same `Referer` the first request would send to that URL.

#### Scenario: Cross-origin URL download sends only the document's origin as Referer

- **WHEN** Safari has `https://shop.example.com/product/42?token=abc#reviews` loaded
- **AND** the user runs `safari-browser save-image out.jpg --url shop.example.com --element "img.hero"`
- **AND** the img's src is `https://cdn.shop.example.com/assets/hero.jpg`
- **THEN** the outgoing HTTPS request to the CDN SHALL include the header `Referer: https://shop.example.com/`
- **AND** SHALL include a `User-Agent` header matching the Safari browser's UA string

#### Scenario: Same-origin URL download sends the document URL without its fragment

- **WHEN** Safari has `https://shop.example.com/product/42?token=abc#reviews` loaded
- **AND** the img's src is `https://shop.example.com/assets/hero.jpg`
- **THEN** the outgoing request SHALL include the header `Referer: https://shop.example.com/product/42?token=abc`

#### Scenario: HTTPS document downloading over HTTP sends no Referer

- **WHEN** Safari has `https://shop.example.com/product/42` loaded
- **AND** the img's src is `http://cdn.example.net/hero.jpg`
- **THEN** the outgoing request SHALL NOT include the `Referer` header

#### Scenario: Cross-origin redirect drops Referer

- **WHEN** the CDN at `https://cdn.shop.example.com/assets/hero.jpg` returns a `302` redirect to `https://third-party.example/resized/hero.jpg`
- **THEN** the request to `third-party.example` SHALL NOT include the `Referer` header
- **AND** SHALL still include the `User-Agent` header
