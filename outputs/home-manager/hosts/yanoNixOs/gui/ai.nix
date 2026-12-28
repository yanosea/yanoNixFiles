# home ai module
{
  config,
  lib,
  pkgs,
  username,
  ...
}:
let
  # deepseek harness ships no linux desktop app: run dsh web and show it in a
  # vivaldi app window with its own profile, so the server stops with the window
  dshDesktop = pkgs.writeShellApplication {
    name = "dsh-desktop";
    runtimeInputs = with pkgs; [
      coreutils
      gnugrep
      libnotify
    ];
    text = ''
      tmp=$(mktemp -d)
      server=
      trap '[ -z "$server" ] || kill "$server" 2>/dev/null; rm -rf "$tmp"' EXIT
      cd "$HOME"
      # a launcher has no interactive zsh, so the keys come from sops
      ${pkgs.zsh}/bin/zsh -lc '
        for key in FIRECRAWL_API_KEY TAVILY_API_KEY; do
          export $key="$(cat "$XDG_DATA_HOME/sops/$key" 2>/dev/null)"
        done
        exec ${pkgs.dsh}/bin/dsh web --no-open --port 0
      ' >"$tmp/log" 2>&1 &
      server=$!
      url=
      for _ in $(seq 60); do
        url=$(grep -m1 -o 'http://127\.0\.0\.1:[0-9]*/?token=[A-Za-z0-9_-]*' "$tmp/log" || true)
        if [ -n "$url" ] || ! kill -0 "$server" 2>/dev/null; then break; fi
        sleep 1
      done
      if [ -z "$url" ]; then
        notify-send "DeepSeek Harness" "dsh web did not start" || true
        exit 1
      fi
      "''${DSH_DESKTOP_BROWSER:-${pkgs.vivaldi}/bin/vivaldi}" \
        --app="$url" --class=dsh-desktop --no-default-browser-check --no-first-run \
        --user-data-dir="''${XDG_DATA_HOME:-$HOME/.local/share}/dsh-desktop/vivaldi"
    '';
  };
in
{
  # home
  home = {
    packages = with pkgs; [
      antigravity-ide
      chatgpt
      claude-desktop
      comfyui
      dshDesktop
      gst_all_1.gst-libav
      gst_all_1.gst-plugins-bad
      gst_all_1.gst-plugins-base
      gst_all_1.gst-plugins-good
      gst_all_1.gst-plugins-ugly
      gst_all_1.gstreamer
      invokeai
      libGL
      libX11
      libXcursor
      libXext
      libXi
      libXrandr
      libglvnd
      libxcb
      libxkbcommon
      opencode2-desktop
      wayland
    ];
    sessionVariables = {
      # aistudio's GUI plays video with GStreamer when run outside its nix-shell
      GST_PLUGIN_SYSTEM_PATH_1_0 = lib.makeSearchPath "lib/gstreamer-1.0" (
        with pkgs.gst_all_1;
        [
          gst-libav
          gst-plugins-bad
          gst-plugins-base
          gst-plugins-good
          gst-plugins-ugly
          gstreamer
        ]
      );
    };
    file = {
      ".local/bin/start-comfyui" = {
        executable = true;
        text = ''
          #!/usr/bin/env bash
          set -e
          # Setup config directories
          mkdir -p ${config.home.homeDirectory}/ghq/github.com/${username}/ai/workflows
          ln -sf ${config.xdg.configHome}/comfyui/extra_model_paths.yaml ${config.home.homeDirectory}/.local/share/extra_model_paths.yaml
          # Set environment
          export CUDA_VISIBLE_DEVICES=0
          export COMFYUI_ROOT=${config.home.homeDirectory}/.local/share/comfyui
          export PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True
          echo "Starting ComfyUI on http://127.0.0.1:8188"
          echo "Press Ctrl+C to stop"
          # Run inside FHS environment
          exec ${pkgs.comfyui}/bin/comfyui ${pkgs.writeShellScript "comfyui-inner" ''
            set -e
            cd ${config.home.homeDirectory}/.local/share
            # Link the custom nodes shared from the ai repository. Called from
            # inside the ComfyUI checkout, so custom_nodes is relative.
            link_custom_nodes() {
              for node_dir in ${config.home.homeDirectory}/ghq/github.com/${username}/ai/custom_nodes/*/; do
                if [ -d "$node_dir" ]; then
                  node_name=$(basename "$node_dir")
                  if [ ! -e "custom_nodes/$node_name" ]; then
                    ln -sf "$node_dir" "custom_nodes/$node_name"
                    echo "Linked custom node: $node_name"
                  fi
                fi
              done
            }
            # Initial setup if needed
            if [ ! -f "comfyui/.comfyui-installed" ]; then
              # Check if ComfyUI is actually cloned (not just an empty directory)
              if [ ! -f "comfyui/main.py" ]; then
                echo "Cloning ComfyUI repository..."
                rm -rf comfyui
                git clone https://github.com/comfyanonymous/ComfyUI.git comfyui
              fi
              cd comfyui
              echo "Creating virtual environment..."
              python3.12 -m venv venv
              source venv/bin/activate
              echo "Installing dependencies..."
              pip install --upgrade pip
              pip install torch torchvision torchaudio --extra-index-url https://download.pytorch.org/whl/cu121
              pip install -r requirements.txt
              pip install websocket-client
              # Setup custom_nodes and workflows directories
              mkdir -p custom_nodes
              mkdir -p user/default
              # Link custom nodes from the ai repository
              link_custom_nodes
              # Setup workflows symlink to the ai repository
              if [ ! -L "user/default/workflows" ]; then
                rm -rf user/default/workflows
                ln -sf ${config.home.homeDirectory}/ghq/github.com/${username}/ai/workflows user/default/workflows
                echo "Created symlink: workflows -> ~/ghq/github.com/${username}/ai/workflows"
              fi
              # Link extra_model_paths.yaml
              ln -sf ${config.home.homeDirectory}/.local/share/extra_model_paths.yaml extra_model_paths.yaml
              # Install ComfyUI Manager
              if [ ! -d "custom_nodes/ComfyUI-Manager" ]; then
                echo "Installing ComfyUI Manager..."
                cd custom_nodes
                git clone https://github.com/ltdrdata/ComfyUI-Manager.git
                cd ComfyUI-Manager
                pip install -r requirements.txt
                cd ../..
              else
                echo "ComfyUI Manager already installed, skipping..."
              fi
              # Install custom node dependencies
              echo "Installing custom node dependencies..."
              for req_file in custom_nodes/*/requirements.txt; do
                if [ -f "$req_file" ]; then
                  echo "Installing dependencies from $req_file..."
                  pip install -r "$req_file" --quiet || true
                fi
              done
              if [ $? -eq 0 ]; then
                touch .comfyui-installed
              else
                echo "Installation failed!"
                exit 1
              fi
            fi
            # Start ComfyUI
            cd ${config.home.homeDirectory}/.local/share/comfyui
            if [ -f ".comfyui-installed" ] && [ -d "venv" ]; then
              source venv/bin/activate
              # Link custom nodes from the ai repository (check on every startup)
              link_custom_nodes
              # Check if custom node dependencies need to be installed
              deps_hash=$(find custom_nodes -name "requirements.txt" -exec cat {} \; 2>/dev/null | md5sum | cut -d' ' -f1)
              if [ ! -f ".deps_hash" ] || [ "$(cat .deps_hash 2>/dev/null)" != "$deps_hash" ]; then
                echo "Installing custom node dependencies (this only runs when requirements change)..."
                for req_file in custom_nodes/*/requirements.txt; do
                  if [ -f "$req_file" ]; then
                    node_name=$(dirname "$req_file" | xargs basename)
                    echo "  Installing deps for $node_name..."
                    pip install -r "$req_file" --quiet 2>/dev/null || true
                  fi
                done
                # Install extra dependencies not listed in requirements.txt
                pip install soundfile av --quiet 2>/dev/null || true
                echo "$deps_hash" > .deps_hash
              fi
              echo "Starting ComfyUI server..."
              exec python main.py --listen 127.0.0.1 --port 8188 --output-directory ${config.home.homeDirectory}/google_drive/ai/outputs/comfyui
            else
              echo "ComfyUI not properly installed!"
              exit 1
            fi
          ''}
        '';
      };
      ".local/bin/start-invokeai" = {
        executable = true;
        text = ''
          #!/usr/bin/env bash
          set -e
          # Setup config
          rm -f ${config.home.homeDirectory}/.local/share/invokeai/invokeai.yaml \
                ${config.home.homeDirectory}/.local/share/invokeai/invokeai.yaml.bak
          cp ${config.xdg.configHome}/invokeai/invokeai.yaml ${config.home.homeDirectory}/.local/share/invokeai/invokeai.yaml
          # The source lives in the Nix store, so the copy inherits its read-only
          # mode. InvokeAI migrates this file in place when its schema moves on
          # (6.14.1 does), and a read-only copy makes it die at startup with
          # PermissionError before it ever listens.
          chmod u+w ${config.home.homeDirectory}/.local/share/invokeai/invokeai.yaml
          # Setup models directory and symlinks
          mkdir -p ${config.home.homeDirectory}/.local/share/invokeai/models
          echo "Creating symlinks for AI resources..."
          # The assets moved out of Google Drive, so every link made under the
          # old layout dangles. ln refuses to overwrite one, so clear them first.
          find ${config.home.homeDirectory}/.local/share/invokeai/models -maxdepth 1 -xtype l -delete
          # Function to link files from a directory
          link_resources() {
            local source_dir=$1
            local resource_type=$2
            local extensions=$3
            if [ -d "$source_dir" ]; then
              for ext in $extensions; do
                for file in "$source_dir"/*."$ext"; do
                  if [ -f "$file" ]; then
                    file_name=$(basename "$file")
                    target="${config.home.homeDirectory}/.local/share/invokeai/models/$file_name"
                    if [ ! -e "$target" ]; then
                      ln -s "$file" "$target"
                      echo "  Linked $resource_type: $file_name"
                    fi
                  fi
                done
              done
            fi
          }
          # Link Anima diffusion models (the DiT itself)
          link_resources "${config.home.homeDirectory}/.local/share/ai-assets/diffusion_models" "diffusion model" "safetensors"
          # Link the Qwen3 text encoder
          link_resources "${config.home.homeDirectory}/.local/share/ai-assets/text_encoders" "text encoder" "safetensors"
          # Link LoRAs
          link_resources "${config.home.homeDirectory}/.local/share/ai-assets/loras" "LoRA" "safetensors"
          # Link VAE
          link_resources "${config.home.homeDirectory}/.local/share/ai-assets/vae" "VAE" "safetensors pt pth ckpt"
          # Set environment
          export CUDA_VISIBLE_DEVICES=0
          export INVOKEAI_ROOT=${config.home.homeDirectory}/.local/share/invokeai
          export PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True
          echo "Starting InvokeAI on http://127.0.0.1:9090"
          echo "Press Ctrl+C to stop"
          # Run inside FHS environment
          exec ${pkgs.invokeai}/bin/invokeai ${pkgs.writeShellScript "invokeai-inner" ''
                        set -e
                        cd ${config.home.homeDirectory}/.local/share/invokeai
                        # Initial setup if needed
                        if [ ! -f ".invokeai-installed" ]; then
                          echo "Setting up InvokeAI for the first time..."
                          python3.12 -m venv venv
                          source venv/bin/activate
                          pip install --upgrade pip
                          pip install "InvokeAI[xformers]" --upgrade
                          if [ $? -eq 0 ]; then
                            touch ${config.home.homeDirectory}/.local/share/invokeai/.invokeai-installed
                          else
                            echo "Installation failed!"
                            exit 1
                          fi
                        else
                          # Keep it current on every launch. A failure here must not stop
                          # the server: it starts on the version already installed, which
                          # is what was running a moment ago.
                          source venv/bin/activate
                          echo "Checking for an InvokeAI upgrade..."
                          pip install "InvokeAI[xformers]" --upgrade \
                            || echo "Upgrade skipped (pip failed); starting the installed version."
                        fi
                        # Install and patch CLIP Interrogator node if not present
                        if [ -f "venv/bin/activate" ]; then
                          source venv/bin/activate
                          if [ ! -d "nodes/clipInterrogator-invokeai-node" ]; then
                            echo "Installing CLIP Interrogator node..."
                            mkdir -p nodes
                            cd nodes
                            git clone https://github.com/Trase1/clipInterrogator-invokeai-node.git
                            cd clipInterrogator-invokeai-node
                            pip install clip-interrogator==0.6.0
                            # Patch for InvokeAI 6.9.0 compatibility
                            echo "Patching CLIP Interrogator node for InvokeAI 6.9.0..."
                            cat > clipInterrogator_node.py << 'PATCH_EOF'
            from invokeai.invocation_api import (
                BaseInvocation,
                BaseInvocationOutput,
                invocation,
                invocation_output,
                InputField,
                OutputField,
                InvocationContext,
                ImageField,
            )
            from PIL import Image
            import torch
            try:
                from clip_interrogator import Config, Interrogator
            except ImportError:
                print("clip-interrogator is not installed, please install it with 'pip install clip-interrogator'")
                exit(1)
            @invocation_output("clip_interrogator_output")
            class CLIPInterrogatorOutput(BaseInvocationOutput):
                """Output for CLIP Interrogator with positive and negative prompts"""
                positive: str = OutputField(description="Positive prompt describing the image")
                negative: str = OutputField(description="Negative prompt for undesired elements")
            @invocation(
                "CLIPInterrogator",
                title="CLIP Interrogator",
                tags=["CLIP", "prompt", "interrogation"],
                category="image",
                version="0.1.0",
            )
            class clipInterrogatorInvocation(BaseInvocation):
                """Generates prompt from given picture with CLIP interrogator"""
                image: ImageField = InputField(description="The input image")
                clip_model: str = InputField(
                    default="ViT-L-14/openai",
                    description="CLIP model to use (ViT-L-14/openai: 75-79% SFW-filtered, ViT-H-14/laion2b_s32b_b79k: 80.5% NSFW-capable - BEST FOR 12GB VRAM, ViT-bigG-14/laion2b_s39b_b160k: 82.1% NSFW-capable - requires 16GB+ VRAM)"
                )
                mode: str = InputField(
                    default="best",
                    description="Interrogation mode: 'best' for highest quality, 'fast' for speed, 'classic' for SD1.5"
                )
                chunk_size: int = InputField(
                    default=2048,
                    description="Batch size for CLIP processing (higher = more VRAM, faster processing, ViT-L-14 default: 2048)"
                )
                caption_max_length: int = InputField(
                    default=64,
                    description="Maximum caption length in tokens (default: 32, higher = more detailed captions)"
                )
                caption_model_name: str = InputField(
                    default="blip-large",
                    description="BLIP caption model (blip-base: faster/lower VRAM, blip-large: better quality)"
                )
                flavor_intermediate_count: int = InputField(
                    default=2048,
                    description="Number of flavor candidates before ranking (default: 2048, low VRAM: 1024)"
                )
                max_flavors: int = InputField(
                    default=32,
                    description="Maximum flavor phrases for best mode (higher = more detailed prompts, 8-32 recommended)"
                )
                min_flavors: int = InputField(
                    default=32,
                    description="Minimum flavor phrases for best mode (higher = more consistent detail, default: 8, recommended: 16-24)"
                )
                def invoke(self, context: InvocationContext) -> CLIPInterrogatorOutput:
                    device = torch.device('cuda' if torch.cuda.is_available() else 'cpu')
                    if not torch.cuda.is_available():
                        context.logger.warning("CUDA is not available, using CPU. Warning: this will be very slow!")
                    config = Config(
                        device=device,
                        clip_model_name=self.clip_model,
                        chunk_size=self.chunk_size,
                        caption_max_length=self.caption_max_length,
                        caption_model_name=self.caption_model_name,
                        flavor_intermediate_count=self.flavor_intermediate_count,
                        quiet=False
                    )
                    image = context.images.get_pil(self.image.image_name).convert('RGB')
                    ci = Interrogator(config)
                    # Generate positive prompt based on mode
                    if self.mode == 'best':
                        prompt = ci.interrogate(image, min_flavors=self.min_flavors, max_flavors=self.max_flavors)
                    elif self.mode == 'fast':
                        prompt = ci.interrogate_fast(image, max_flavors=self.max_flavors)
                    elif self.mode == 'classic':
                        prompt = ci.interrogate_classic(image)
                    else:
                        prompt = ci.interrogate_fast(image, max_flavors=self.max_flavors)  # fallback to fast
                    context.logger.info(f"Generated prompt ({self.mode} mode): {prompt}")
                    return CLIPInterrogatorOutput(positive=prompt, negative="")
            PATCH_EOF
                            echo "CLIP Interrogator node patched successfully!"
                            cd ../..
                          else
                            # Ensure dependencies are installed (e.g. after venv recreation)
                            if ! python -c "import clip_interrogator" 2>/dev/null; then
                              echo "Reinstalling CLIP Interrogator dependencies..."
                              pip install clip-interrogator==0.6.0
                            fi
                          fi
                        fi
                        # Start InvokeAI
                        if [ -f ".invokeai-installed" ] && [ -d "venv" ]; then
                          source venv/bin/activate
                          exec invokeai-web --root ${config.home.homeDirectory}/.local/share/invokeai
                        else
                          echo "InvokeAI not properly installed!"
                          exit 1
                        fi
          ''}
        '';
      };
    };
    activation = {
      # a switch only restarts a changed unit, so a unit that died over a stray
      # service stays dead. start it here; ExecStartPre frees the port first
      opencodeService = lib.hm.dag.entryAfter [ "reloadSystemd" ] ''
        if ! ${pkgs.systemd}/bin/systemctl --user is-active --quiet opencode.service; then
          $DRY_RUN_CMD ${pkgs.systemd}/bin/systemctl --user start opencode.service \
            || echo "opencode.service start failed; run it by hand" >&2
        fi
      '';
    };
  };
  # systemd
  systemd = {
    user = {
      # opencode's background service from boot, so `opencode pair --remote`
      # reaches it before anyone logs in. remote access and the password live
      # in ~/.config/opencode/service.json, which opencode itself rewrites
      services = {
        opencode = {
          Unit = {
            Description = "OpenCode background service";
            # the keys below are read once at start, so wait for their decryption
            After = [ "sops-nix.service" ];
            # the unit text only changes on an opencode bump, so name the config
            # trees here: a plugin, opencode.jsonc, AGENTS.md or generated
            # opencode.json edit restarts the service too. a reload kept the
            # old plugin store paths and its rpc answered 400, so restart even
            # though it cuts sessions. builtins.path keeps each trigger to its
            # own tree, not the whole flake
            X-Restart-Triggers = [
              (builtins.path {
                path = ../../../../../configs/agents;
                name = "opencode-agents";
              })
              (builtins.path {
                path = ../../../../../configs/opencode;
                name = "opencode-config";
              })
            ];
          };
          Service = {
            # the cli starts its own `serve --service` when it finds none, and
            # that stray holds the port, so this unit exits 0 and stays dead.
            # kill it first; the bracket keeps the pattern out of pkill's own
            # match, and the dash makes a miss harmless
            ExecStartPre = "-${pkgs.procps}/bin/pkill -f '[s]erve --service'";
            # a login shell for the same PATH and XDG dirs as a terminal; the
            # tavily and premium keys are otherwise only exported by interactive zsh.
            # $$ keeps systemd from expanding the variables itself. the store
            # path changes the unit on every opencode bump, so switch restarts
            # it; via PATH an old server lingers and the new cli, on a version
            # mismatch, stops it and respawns one outside the unit.
            # `serve --service` stays in the foreground, hence exec
            Type = "exec";
            ExecReload = "${pkgs.opencode}/bin/opencode reload";
            ExecStart = "${pkgs.zsh}/bin/zsh -lc 'export FIRECRAWL_API_KEY=\"$$(cat \"$$XDG_DATA_HOME/sops/FIRECRAWL_API_KEY\" 2>/dev/null)\" OPENROUTER_API_KEY=\"$$(cat \"$$XDG_DATA_HOME/sops/OPENROUTER_API_KEY\" 2>/dev/null)\" OPENROUTER_PREMIUM_API_KEY=\"$$(cat \"$$XDG_DATA_HOME/sops/OPENROUTER_PREMIUM_API_KEY\" 2>/dev/null)\" TAVILY_API_KEY=\"$$(cat \"$$XDG_DATA_HOME/sops/TAVILY_API_KEY\" 2>/dev/null)\"; exec ${pkgs.opencode}/bin/opencode serve --service'";
            Restart = "always";
            RestartSec = 10;
          };
          Install = {
            WantedBy = [ "default.target" ];
          };
        };
      };
      tmpfiles = {
        rules = [
          "d ${config.home.homeDirectory}/google_drive/ai 0755 - - -"
          "d ${config.home.homeDirectory}/.local/share/ai-assets 0755 - - -"
          "d ${config.home.homeDirectory}/.local/share/ai-assets/diffusion_models 0755 - - -"
          "d ${config.home.homeDirectory}/.local/share/ai-assets/text_encoders 0755 - - -"
          "d ${config.home.homeDirectory}/.local/share/ai-assets/loras 0755 - - -"
          "d ${config.home.homeDirectory}/.local/share/ai-assets/vae 0755 - - -"
          "d ${config.home.homeDirectory}/.local/share/ai-assets/video 0755 - - -"
          "d ${config.home.homeDirectory}/google_drive/ai/outputs 0755 - - -"
          "d ${config.home.homeDirectory}/google_drive/ai/outputs/comfyui 0755 - - -"
          "d ${config.home.homeDirectory}/.local/share/invokeai 0755 - - -"
          "d ${config.home.homeDirectory}/.local/share/invokeai/models 0755 - - -"
        ];
      };
    };
  };
  # xdg
  xdg = {
    desktopEntries = {
      dsh-desktop = {
        name = "DeepSeek Harness";
        genericName = "AI Coding Agent";
        exec = "${dshDesktop}/bin/dsh-desktop";
        icon = "utilities-terminal";
        categories = [ "Development" ];
      };
    };
  };
}
