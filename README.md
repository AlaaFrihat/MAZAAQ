# MAZAAQ | مَذاق — Specialty Coffee Roastery & Store

A bilingual (**Arabic RTL / English LTR**) specialty coffee e-commerce store built on **nopCommerce 5.00.2** and **.NET 10**, featuring a custom **Espresso & Copper** luxury theme, **60 curated coffee & brewing products**, **JOD** pricing, **PayPal Sandbox** integration, custom **PDF invoices**, and a **local AI Coffee Finder** powered by **Ollama (`embeddinggemma:300m`)**.

---

## Key Features

- **Bilingual Storefront (AR / EN):** Full RTL/LTR support with localized catalog, categories, checkout, and PDF invoices (`ar-JO` default + `en-US`).
- **Espresso & Copper Theme:** Custom editorial design (`#24160E` espresso, `#8B4D24` copper, `#FAF6F1` warm cream, `#E5B77B` gold) with local `Cormorant Garamond`, `Manrope`, and `Noto Sans Arabic` fonts.
- **Curated Coffee Catalog (60 Products × 4 Collections):**
  - **Filter Coffee (`/filter-coffee`):** 15 single-origin pour-over roasts
  - **Espresso Beans (`/espresso-beans`):** 15 espresso blends & single origins
  - **Arabic Coffee (`/arabic-coffee`):** 15 traditional cardamom, saffron & blonde roasts
  - **Brewing Gear (`/brewing-gear`):** 15 drippers, kettles, grinders, and scales
- **Local AI Coffee Finder (`/coffee-finder` & Floating Assistant):**
  - Uses **Ollama** locally (`http://127.0.0.1:11434`) with **`embeddinggemma:300m`** (768-dim embeddings).
  - Performs **semantic cosine similarity** over live catalog descriptions with explicit **budget (JOD)** and **category** filters, plus side-by-side product comparison in chat.
  - Zero external paid APIs or API keys required.
- **Checkout, Coupons & PDF Invoices:**
  - Local Jordan delivery (`3.000 JOD`, free from `100.000 JOD`).
  - Demo coupons: **`MAZAAQ10`** (10% off) and **`MAZAAQ5`** (5 JOD off).
  - Cash on Delivery (`Payments.CheckMoneyOrder`) and optional **PayPal Sandbox** (`Payments.NafasSandbox`, fixed demo rate `1 JOD = 1.41 USD`).
  - Branded **MAZAAQ | مَذاق** PDF order invoices.

---

## Prerequisites

- [.NET 10 SDK](https://dotnet.microsoft.com/) (see `global.json`)
- **SQL Server** (Express or Developer) with Windows Integrated Authentication
- [Ollama](https://ollama.com/) with `embeddinggemma:300m`:
  ```powershell
  ollama pull embeddinggemma:300m
  ```

---

## Quick Setup (New Machine)

1. **Clone & build plugins:**
   ```powershell
   git clone https://github.com/AlaaFrihat/MAZAAQ.git
   cd MAZAAQ
   ./Setup-Abaq.ps1
   ```

2. **Install database:**
   Run the store once:
   ```powershell
   dotnet run --no-build --project src/Presentation/Nop.Web/Nop.Web.csproj --no-launch-profile --urls http://localhost:5090
   ```
   Open `http://localhost:5090`, complete the nopCommerce installer using **SQL Server** (`localhost`), database **`MazaqStore`** (uncheck *Create sample data*), then stop the app (`Ctrl+C`).

3. **Import MAZAAQ catalog, settings & Arabic localization:**
   ```powershell
   powershell -ExecutionPolicy Bypass -File tools/Import-NafasStore.ps1 -Database 'MazaqStore'
   ```

4. **Run the store:**
   ```powershell
   ./Start-Nafas.ps1
   ```
   - Storefront: `http://localhost:5090`
   - All Coffee: `http://localhost:5090/coffee`
   - AI Coffee Finder: `http://localhost:5090/coffee-finder`
   - Admin Panel: `http://localhost:5090/admin`

---

## Optional: PayPal Sandbox

Set your PayPal Developer Sandbox credentials as environment variables (or in your local `Properties/launchSettings.json`, which is gitignored):

```powershell
$env:NAFAS_SANDBOX_CLIENT_ID = "<your-sandbox-client-id>"
$env:NAFAS_SANDBOX_SECRET    = "<your-sandbox-secret>"
dotnet run --no-build --project src/Presentation/Nop.Web/Nop.Web.csproj --no-launch-profile --urls http://localhost:5090
```

---

## Project Structure

- `src/Presentation/Nop.Web/Themes/Nafas/` — Custom Espresso & Copper theme, views, CSS, fonts, and AI chat/finder scripts
- `src/Presentation/Nop.Web/Controllers/NafasController.cs` — Semantic AI recommendation endpoint (`/nafas/recommend`), `/coffee`, `/coffee-finder`, and sample PDF invoice
- `src/Presentation/Nop.Web/Controllers/NafasSandboxController.cs` — PayPal Sandbox checkout & capture flow
- `src/Libraries/Nop.Services/Common/Pdf/InvoiceDocument.cs` — Branded MAZAAQ PDF invoice generator
- `store-data/` — `catalog.json` (60 products), `store-settings.json`, `localization/ar-JO.json`, and product images
- `tools/` — Database importer (`Import-NafasStore.ps1`), logo updater (`Update-MazaqLogos.ps1`), and verification scripts

---

## License

Built on [nopCommerce](https://www.nopcommerce.com/) (GPL-3.0). "Powered by nopCommerce" attribution is preserved in the footer.
