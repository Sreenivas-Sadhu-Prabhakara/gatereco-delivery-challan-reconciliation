# GateReco - delivery challan reconciliation for site stores

Part of [Open MSME](https://sreenivas-sadhu-prabhakara.github.io/openmsme/): open-source tools for
micro and small businesses in India and the Philippines.

**Explainer page:**
<https://sreenivas-sadhu-prabhakara.github.io/gatereco-delivery-challan-reconciliation/>

A lorry arrives at a site gate with a delivery challan. The challan says 200 bags, 180 come off the
vehicle, 15 of those are torn and go back, and the bill comes for 200. **Received, accepted and
rejected are three different quantities**, and a gate register that keeps only one of them is how
short supply, quality rejects and over-billing go unnoticed. GateReco keeps all three, against the
purchase order, and derives running site stock by replaying them.

## What it does

- Records a **gate receipt** per delivery: challan number, the date printed on the challan, the
  supplier, the purchase-order line, how much was **received** off the vehicle and how much was
  **rejected** at the gate. **Accepted** is the subtraction, and it is the only quantity that moves
  site stock. A row where received does not equal accepted plus rejected is refused.
- Flags the mismatches, each one **naming the two quantities it compared**: short supply
  (`received 180 bag against ordered 200 bag - short by 20 bag`), over-supply beyond what the order
  covers, partial reject, full reject, and short-after-rejection, where the full quantity arrived
  but part of it was refused so less than the order went into stock.
- Keeps **"no challan recorded" and "nothing delivered" apart**. An order line nobody has written up
  reports no quantity at all - `not recorded`, never `0`. A challan recorded saying nothing arrived
  is a separate, asserted zero.
- Records a delivery **with no purchase order linked** rather than losing it, and holds it visibly
  **out of site stock** until a correction links it. Nothing reaches stock silently.
- **Refuses** a challan counted in a unit the order was not written in, rather than converting it.
- Derives **site stock** by replaying the register: accepted in, issued out, per material and per
  unit. Stock is never a stored number. More issued than ever arrived reads as negative, loudly.
- Records an **e-way bill number** and checks its *shape* locally against a figure you confirm.
  It does not verify the number with any authority - see "Scope and accuracy".
- Exports the register (with every hash), the reconciliation worksheet and derived stock as CSV.

### A worked example

PO-1 orders 200 bags of OPC 53 cement.

| Step | Register | Reconciliation of PO-1 line 1 | Site stock |
|------|----------|-------------------------------|------------|
| Order added, nothing delivered | empty | **No challan recorded**, received `not recorded` | - |
| DC-1: 120 received, 0 rejected | row 1 | **Short supply**: received 120 bag against ordered 200 bag - short by 80 bag | 120 bag |
| DC-2: 100 received, 15 rejected | row 2 | **Over-supply**: received 220 bag against ordered 200 bag - 20 bag more than this order line covers. **Partial reject**: rejected 15 bag of 220 bag received | 205 bag |
| 50 bags issued to the works | row 3 | unchanged | 155 bag |
| DC-2 was miscounted | row 4 supersedes row 2 | recomputed from the corrected row; both rows stay in the register | recomputed |

## Who it's for

Site storekeepers, contractors and project engineers on building sites in India and the Philippines,
who keep the gate register in a notebook today - where a short supply is found weeks later when
somebody compares the bill against the order, if anybody ever does.

## The named rules it implements

| Rule / requirement | What this tool does with it | Status |
|---|---|---|
| Rule 138, Central Goods and Services Tax Rules, 2017 (India) - the rule that requires an e-way bill for a movement of goods | Records the e-way bill number against the gate receipt, as entered, and shows it in the register and in the export. **Nothing is verified with the portal or any authority.** | Cited by name only. No threshold, validity period, distance band, form number or exemption is stated anywhere in this tool, because none could be stated with confidence. Look them up on the e-way bill portal. |
| Digits in an e-way bill number | A **user-editable parameter** in one file (`lib/domain/rules.dart`), defaulting to 12 and **not** treated as confirmed. Until you confirm it in Settings the app reports *nothing* about any number's shape. | **Unverified / check current rules.** Confirming it records only that *you* checked it. |
| Philippines | No e-way bill exists there; the field is optional and labelled as India-only. | - |

Nothing else in this tool is derived from a regulation. The reconciliation is arithmetic on your own
purchase orders and your own counts.

## Install and run

Flutter 3.44 or newer. The repository holds no platform folders and no build output, so add the
platform you want first.

```sh
git clone https://github.com/sreenivas-sadhu-prabhakara/gatereco-delivery-challan-reconciliation.git
cd gatereco-delivery-challan-reconciliation

flutter pub get
flutter test      # register, reconciliation, exports and the screens
flutter analyze

flutter create --platforms=android .   # or ios, macos, linux, windows
flutter run
flutter build apk --release
```

Three dependencies, each doing something the app cannot do itself: `crypto` (SHA-256 for the hash
chain), `shared_preferences` (keep the register on the device) and `flutter_lints` (dev only).

### Fonts, and why there is no web build

`flutter build web` fetches CanvasKit from Google's CDN by default, and Flutter on the web fetches a
Noto fallback font **per character** for anything it decides the bundled font does not cover - an em
dash, a middle dot or a curly apostrophe is enough, even when the bundled font declares the glyph.
Either one would break this app's promise that it makes no network calls. So:

- **No web build is published.** The page under `docs/` is a hand-written static page, not a Flutter
  build; it loads its own stylesheet and script and nothing else. Verified in a headless browser:
  zero external requests, zero console errors.
- **Roboto is bundled** from the Flutter SDK under `assets/fonts/`, with its Apache-2.0 licence
  (`assets/fonts/Roboto_LICENSE.txt`), and named as the app's font family.
- **The app's own text is plain ASCII**, enforced by `test/ascii_strings_test.dart` with a pinned
  (and currently empty) allow-list of non-ASCII characters. The allow-list is empirical:
  **re-verify it after any Flutter SDK upgrade.**
- If you build for the web yourself, self-host CanvasKit (`--no-web-resources-cdn`, or
  `--dart-define=FLUTTER_WEB_CANVASKIT_URL=` pointing at your own host) and check your browser's
  network tab before trusting the promise.

## The register, and how to re-check it yourself

The register is **append-only**: no edit path, no delete path, no back-dating anywhere in the app. A
correction is a new row naming the row it supersedes; both rows stay in the register and both keep
their hashes. The time a row was written comes from the device clock; the date printed on the challan
is a separate field, labelled as what the paper asserts.

Each row's SHA-256 hash is taken over its **canonical form**: a JSON array whose first element is the
version tag `gatereco-entry-v1` and whose second is the previous row's hash (the first row chains
from 64 zeros), followed by the row's fields in this fixed order:

```
[version, prevHash, seq, id, kind, recordedAt, eventDate, material, unit,
 receivedMilli, acceptedMilli, rejectedMilli, issuedMilli, challanNo, supplier,
 poNumber, poLineId, ewayBillNo, photoRef, note, supersedesId]
```

Dates are UTC ISO-8601, quantities are integers in thousandths of the unit, absent fields are
`null`. The version tag is stored on every row, so a later version can add a field without making
existing registers verify as broken. The exported CSV carries `prev_hash`, `hash` and the canonical
version per row, so the chain can be re-walked with any SHA-256 tool. The app's own chain check names
the row where a break starts; `test/register_test.dart` proves it by editing a quantity in a
serialised register and reading it back.

## Scope and accuracy - what it does NOT do

- **It does not verify an e-way bill.** It makes no network calls, so it cannot. It records the
  number and, once you have confirmed the expected length, says whether it has that many digits.
  It states no threshold, validity period, distance band or form number, and invents none.
- **It does not convert between units.** A challan in kg against an order in bags is refused. This
  tool does not know what a bag of your material weighs.
- **It does not check prices, rates or invoices.** It compares quantities. The rate on an order is
  kept as text and never used in any arithmetic. Over-billing shows up here as the gap between what
  the order covers, what arrived and what was accepted - the bill itself is yours to check.
- **It does not take the photograph.** Photograph the challan with the camera app and note where the
  file is; the register keeps the reference, never the image.
- **It does not judge quality.** Who rejected what, and why, is yours to write in the note.
- **It does not make anybody compliant, certified or eligible** for anything.
- **It cannot prove a count was right**, only that a row has not been changed since it was written.
- **No sync, no server, no backup.** The register lives on one device. It cannot be opened on a
  second device and two storekeepers cannot keep it at once. If the device is lost, wiped or reset,
  the register goes with it. The CSV export is the only backup and you have to remember to take it.
- A quantity with more than three decimal places is refused rather than rounded. Quantities are
  whole numbers of thousandths of their unit, so nothing drifts; there is no rounding to state.

### Who can read the data

One JSON document in the app's own storage, on one device, and nowhere else. **Anybody who can
unlock that device and open the app can read the whole register** - supplier names, challan numbers,
notes, and the paths of any challan photographs. Lock the device. Challan photographs often show
supplier details and signatures: they are never uploaded, and their paths are left out of every
export (the CSV says only whether a photograph is on file). Nothing in `lib/` opens a socket, and a
test asserts it.

## Licence

MIT - see [LICENSE](LICENSE). Bundled Roboto is Apache-2.0; see
[assets/fonts/Roboto_LICENSE.txt](assets/fonts/Roboto_LICENSE.txt).
