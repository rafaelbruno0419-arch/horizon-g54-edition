# Relatório Técnico — Horizon G54 Edition

Alvo de hardware: **Motorola Moto G54 5G**
* **SoC:** MediaTek Dimensity 7020 (ARM64 / AArch64)
* **CPU:** 2× Cortex-A78 (big) + 6× Cortex-A55 (LITTLE)
* **GPU:** Imagination Technologies **IMG BXM-8-256** (arquitetura PowerVR TBDR — Tile-Based Deferred Rendering com HSR em hardware)
* **Tela:** 1080 × 2400 até 120 Hz
* **OS:** Android 15 (API 35, Vulkan)

---

## 1. Otimizações reais de GPU PowerVR (IMG BXM-8-256)

Todas as otimizações de GPU respeitam a arquitetura Vulkan/`wgpu` original do Horizon, não inventam extensões proprietárias e possuem detecção de capacidade + chave de desligamento (`HORIZON_POWERVR_OPT=0`) para fallback seguro e benchmark A/B.

### 1.1 Detecção oficial do fabricante PowerVR e ARM Mali
* **Arquivo:** `crates/horizon-system/src/lib.rs` (`gpu_vendor`)
* **Mudança:** Adicionado mapeamento para vendor ID `0x1010` (`imagination`) e `0x13b5` (`arm`), além de correspondência por nome (`powervr`, `imagination`, `img bxm`, `img `, `mali`).
* **Impacto:** Identifica corretamente a IMG BXM-8-256 nos logs, relatórios de crash e caminhos condicionais do renderer.

### 1.2 Separação Opaco → Cutout para Hidden Surface Removal (HSR) + Gate TBDR de Occlusion Culling
* **Arquivo:** `crates/horizon-client-render/src/gfx.rs` (`tiled_solid_gpu`, linhas de setup do mesher, `split_solid` e `cull.min_sections`)
* **Mudança:**
  * `tiled_solid_gpu()` antes retornava `true` apenas para `Metal && "Apple"`. Agora também retorna `true` para PowerVR Vulkan (`flat::is_powervr_vulkan(info)`).
  * Isso ativa `mesher::group_parts(true)` e `split_solid`, desenhando toda a geometria 100% opaca antes dos blocos `cutout` com `discard` (folhas, grama, flores). Na arquitetura TBDR da PowerVR, blocos com `discard` forçam o ISP (Image Synthesis Processor) a executar fragment shaders antes de resolver visibilidade; desenhá-los após o terreno opaco permite que o HSR em hardware descarte pixels ocluídos sem rodar fragment shaders desnecessários.
  * Também ativa `cull.min_sections = cull::TILED_MIN_SECTIONS` (1600 seções), evitando que o occlusion culling de 2 passes force flush/reload do tile buffer 1080×2400 para a LPDDR4X em distâncias móveis típicas (6–10 chunks).

### 1.3 Batching Flat por Página de Arena para Redução de Draw Calls
* **Arquivos:** `crates/horizon-client-render/src/gfx/flat.rs` (`is_powervr_vulkan`, `for_vanilla`), `crates/horizon-client-render/src/gfx.rs` (`min_sections`), `crates/horizon-client-render/src/gfx/gpu_culling.rs` (`supported`)
* **Mudança:**
  * Ativa draws agrupados (`flat`) para terreno vanilla em PowerVR Vulkan com `min_sections = 0`, substituindo centenas de draw calls individuais por seção por poucos draws batched por página da arena. Reduz sobrecarga no Tiling Accelerator (TA) e no driver Vulkan mobile.
  * Desabilita a oferta de `gpu_culling` quando `is_powervr_vulkan(info)` está ativo e adiciona `&& !gpu_frame` em `split_solid` para manter consistência arquitetural com o modo flat/TBDR.

### 1.4 Fallback Seguro de Occlusion Culling Raster (`DepthTest::InShader`)
* **Arquivo:** `crates/horizon-client-render/src/gfx/cull.rs` (`supported_raster`)
* **Mudança:** No caminho de fallback raster (caso o driver não suporte Compute Hi-Z), PowerVR (`0x1010`) usa `DepthTest::InShader` em vez de `DepthTest::Early` (mesma proteção já usada pelo projeto para Adreno `0x5143`), evitando conflitos entre escrita em storage buffer no fragment shader e early-Z forçado no hardware TBDR.

### 1.5 Redução de Memória de Swapchain e Buffers Vulkan
* **Arquivos:**
  * `crates/horizon-client-render/src/gfx/output_apply.rs` (`frame_latency`): no Android, fixa `desired_maximum_frame_latency = 2` (triple buffering) em todos os `PresentMode`s em vez de `6` (7 imagens de swapchain). Em 1080×2400 RGBA8, economiza ~41 MiB de memória contígua/DMA-BUF e reduz latência de toque.
  * `crates/horizon-client-render/src/gfx/surface_setup.rs` (`MEMORY_HINTS`): reduz blocos de subalocação Vulkan no Android de `4..16 MiB` para `2..8 MiB`.
  * `crates/horizon-client-render/src/gfx.rs`: reduz `SECTION_UPLOAD_CHUNK` (4 → 2 MiB), `SECTION_COPY_LIMIT` (64 → 32 MiB) e `COMPACT_BUDGET` (32 → 16 MiB) no Android para conter picos de RAM durante exploração rápida.

### 1.6 Resolução Dinâmica com Fallback sem `TIMESTAMP_QUERY`
* **Arquivos:** `crates/horizon-client-render/src/dynamic_resolution.rs` (`observe_or_frame_fallback`), `crates/horizon-client/src/game/runtime/frame_autotune.rs`
* **Mudança:** No código original, a Resolução Dinâmica parava de atuar se o driver Vulkan não entregasse timestamps de GPU. O novo fallback usa janela de mediana de `frame_ms` + `cpu_ms` quando `gpu_ms` é `None`, permitindo que a resolução interna escale automaticamente (ex.: 75%–100% ou 85%–100%) mesmo em drivers PowerVR sem timestamps.

---

## 2. Otimizações de CPU (Dimensity 7020: 2× A78 + 6× A55)

### 2.1 Detecção real de núcleos big.LITTLE no Android
* **Arquivo:** `crates/horizon-threads/src/lib.rs` (`performance_cores`)
* **Mudança:** O código original compilava `performance_cores()` apenas sob `#[cfg(target_os = "linux")]`, deixando o Android retornar `None`. Agora compila em `#[cfg(any(target_os = "linux", target_os = "android"))]`, lê primeiro `/sys/devices/system/cpu/cpu*/cpu_capacity` (padrão do scheduler EAS/ARM64 no Android 15) e cai para `cpufreq/cpuinfo_max_freq` se necessário.

### 2.2 Dimensionamento térmico e anti-contenção dos thread pools
* **Arquivo:** `crates/horizon-threads/src/sizing.rs` (`sizing`, `for_pool_with`)
* **Mudança:** Em um octa-core 2+6, as fórmulas desktop criavam **33 threads** de longa duração (`7 Jobs + 7 TickHelper + 4 ChunkDecoder + 4 SaveCompression + 4 Net + 7 ChunkEncode`). Sob `cfg!(target_os = "android")`, o perfil mobile limita a **14 threads**:
  * `Jobs`: 4 workers em prioridade baixa (`put_helpers_behind` → rodam preferencialmente nos 6× Cortex-A55).
  * `TickHelper`, `ChunkDecoder`, `SaveCompression`, `Net`, `ChunkEncode`: máximo de 2 threads cada.
  * Resultado esperado: menor contenção pelos 2× Cortex-A78 (livres para Render Thread, Server Thread e driver Vulkan), menos memória de pilhas e menor aquecimento em sessões longas.

---

## 3. Experiência Moto G54, Controles, HUD e Benchmark

* **Tela 1080×2400 @ 120 Hz (`HorizonActivity.java`):**
  * Ativa `LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS` (API 30+) / `SHORT_EDGES` (API 28–29).
  * Seleciona dinamicamente `preferredDisplayModeId` para `Auto` (120 Hz), `60`, `90` ou `120 Hz`.
  * Expõe `refresh_rate`, `refresh_rate_hz` e `thermal_status` (`PowerManager.getCurrentThermalStatus()`) via ponte JNI `platform()`.
* **Presets e Defaults (`crates/horizon-client/src/android/mod.rs` e `launcher.rs`):**
  * Defaults calibrados no primeiro start (RD 8, Sim 6, 60 FPS, `resolutionScale:85`, `dynamicResolution:true`, `leafCulling:solid`, `entityCulling:async`, `particleCulling:async`, `overlay:fps`).
  * 4 presets selecionáveis nas Configurações do launcher: **Balanced**, **120Hz**, **Quality** e **Baseline (A/B)**.
* **Sensibilidade de Toque (`controls/menu.rs`, `game/android.rs`, `android/controls.rs`):**
  * Novo controle `Touch sensitivity` (60%–200%) no menu flutuante in-game, aplicado ao olhar por toque e giroscópio, com persistência e backup em `horizon-settings.txt`.
* **HUD de Telemetria (`perf_overlay.rs`) e Benchmark (`tools/g54_benchmark.sh`):**
  * Cálculo de **1% low FPS** sem alocação no heap (buffer fixo na stack).
  * Contador de **stutters (>33,3 ms)**, leitura periódica de **RAM RSS (`/proc/self/status`)** e selo `[G54/PVR]` / `[Orig]`.

---

## 4. Status de Validação (Transparência Técnica)

| Verificação | Status | Observação |
|---|---|---|
| Aplicação exata de todos os patches no código original | **Validado** | Todos os hunks verificados com correspondência única |
| Sintaxe dos scripts Bash (`setup.sh`, `check_deps.sh`, `build.sh`, `android/build.sh`, `android/tools/aapt2`, `tools/g54_benchmark.sh`) | **Validado** | `bash -n` passou sem erros |
| Validação XML (`strings.xml`, `AndroidManifest.xml`) | **Validado** | Parser XML nativo passou sem erros |
| Balanceamento estrutural de chaves/delimitadores nos arquivos Rust/Java alterados | **Validado** | Verificado por script automatizado |
| Compilação `cargo build --target aarch64-linux-android` + Gradle APK | **Pendente no GitHub Actions** | Ambiente de geração não possui `rustc`/`cargo`/Android SDK |
| Medições de FPS, 1% low, temperatura e estabilidade prolongada | **Pendente no Moto G54 físico** | Executar via `Baseline` vs `Balanced`/`120Hz` + `tools/g54_benchmark.sh` |
