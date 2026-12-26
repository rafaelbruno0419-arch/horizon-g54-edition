# Horizon G54 Edition — Minecraft Rust Edition para Motorola Moto G54 5G

Versão personalizada e otimizada do **Horizon Android** construída sobre o código-fonte Rust/Vulkan original, ajustada especificamente para o hardware do **Motorola Moto G54 5G**:

* **SoC:** MediaTek Dimensity 7020 (ARM64 / AArch64)
* **CPU:** 2× Cortex-A78 + 6× Cortex-A55 (big.LITTLE)
* **GPU:** Imagination Technologies **IMG BXM-8-256 (PowerVR TBDR)**
* **Tela:** 1080 × 2400 até 120 Hz (com recorte punch-hole)
* **Sistema:** Android 15 (Vulkan)

---

## Como compilar e baixar o APK direto em `Downloads/` pelo Termux

Como o Horizon é um workspace Rust completo (`wgpu`, `naga`, `wasmtime`, 13.800+ arquivos), compilar nativamente no celular costuma estourar a memória RAM no linker (`lld`). Por isso, o `build.sh` automatiza a compilação via **GitHub Actions** (gratuito e ilimitado em repositório público) e entrega o APK assinado direto em `/storage/emulated/0/Download/horizon-g54-edition.apk`.

### Preparação inicial (apenas na primeira vez)

1. Baixe e extraia `horizon-g54-edition.zip` na pasta `Download` do celular.
2. No Termux, libere acesso ao armazenamento (se ainda não fez):
   ```bash
   termux-setup-storage
   ```
3. Entre na pasta do projeto e execute o setup + login único no GitHub:
   ```bash
   cd ~/storage/downloads/horizon-g54-edition
   bash setup.sh
   gh auth login
   ```
   *(No `gh auth login`, selecione: `GitHub.com` → `HTTPS` → `Yes` → `Login with a web browser` e cole o código no navegador.)*

### Comando único de compilação (todas as vezes)

```bash
cd ~/storage/downloads/horizon-g54-edition && bash build.sh
```

O script faz automaticamente:
1. Verifica dependências e autenticação.
2. Cria/atualiza o repositório `horizon-g54-edition` na sua conta GitHub.
3. Dispara o workflow `.github/workflows/android-g54.yml` (Rust + Android SDK 35 + NDK 27 + Gradle + assinatura).
4. Acompanha o progresso em tempo real.
5. Baixa o APK assinado e copia diretamente para:
   ```text
   /storage/emulated/0/Download/horizon-g54-edition.apk
   ```

> **Dica de tempo:** A primeira compilação na nuvem leva cerca de 15–25 minutos (compila todo o `wgpu`/`wasmtime`). A partir da segunda, o cache do Cargo reduz drasticamente o tempo. Para um build ainda mais rápido sem LTO, rode `bash build.sh --cloud android`.

### Compilação local alternativa (PC Linux x86_64 ou Termux experimental)

Se você tiver um PC Linux ou quiser tentar localmente no Termux (com `ANDROID_HOME` e NDK configurados):

```bash
bash setup.sh --local
bash build.sh --local
```

### Assinatura personalizada (opcional)

Por padrão, o workflow gera uma keystore de desenvolvimento e assina/verifica o APK com `apksigner` automaticamente. Se quiser assinar com sua própria chave de release persistente no GitHub Actions, adicione os 3 secrets em **Settings → Secrets and variables → Actions** do repositório:

* `HORIZON_ANDROID_KEYSTORE_BASE64`
* `HORIZON_ANDROID_KEYSTORE_PASSWORD`
* `HORIZON_ANDROID_KEY_ALIAS`

---

## Recursos incluídos no Horizon G54 Edition

* **Presets do Moto G54 direto nas Configurações do Launcher:**
  * **Balanced (padrão):** 60 Hz, RD 8 / Sim 6, resolução dinâmica 85%→100% alvo 60 FPS, Leaf Culling Solid, Entity/Particle Culling Async, otimizações PowerVR ligadas.
  * **120Hz Competitive:** 120 Hz, RD 6 / Sim 5, resolução dinâmica 75%→100% alvo 120 FPS, nuvens off, Leaf Culling Solid Aggressive, otimizações PowerVR ligadas.
  * **Quality:** 60 Hz, RD 10 / Sim 6, 100% resolução nativa, nuvens Fast, mipmaps 2, otimizações PowerVR ligadas.
  * **Baseline (A/B Original):** Desliga as otimizações PowerVR (`HORIZON_POWERVR_OPT=0`) para comparação direta de desempenho no mesmo mundo.
* **Seletor de taxa de atualização da tela:** `Auto / 60 Hz / 90 Hz / 120 Hz` integrado à API nativa de modos do display.
* **Tela cheia edge-to-edge:** suporte completo ao punch-hole da tela 1080×2400.
* **Controles touchscreen:** nova opção **Touch sensitivity (60%–200%)** no menu flutuante (bola `H`), aplicada tanto ao toque quanto ao giroscópio e salva no backup de controles.
* **HUD de desempenho estendido (`FPS+1%` / `Graph`):** exibe FPS médio, **1% low**, tempo médio/máximo de frame, contagem de **stutters (>33,3 ms)**, **CPU/GPU/wait ms**, **RAM RSS (MiB)** e selo `[G54/PVR]` ou `[Orig]`.

---

## Benchmark A/B no aparelho físico

1. Abra o **Horizon G54**, vá em **Settings → Performance HUD** e deixe em `FPS+1%` ou `Graph`.
2. Selecione **Moto G54 preset → Baseline**, reinicie o app, entre em um mundo fixo e observe o HUD (ou rode `bash tools/g54_benchmark.sh monitor baseline 120`).
3. Volte às **Settings**, mude **Moto G54 preset → Balanced** (ou **120Hz**), reinicie o app, repita exatamente o mesmo percurso e compare (`bash tools/g54_benchmark.sh compare <pasta_a> <pasta_b>`).

Consulte `RELATORIO_TECNICO_G54.md` para o detalhamento técnico completo de cada modificação no código-fonte.
