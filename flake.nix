{
  description = "nix configuration of yanosea";
  # flake inputs must be a literal attrset: nix rejects an imported thunk
  inputs = {
    # skills the clis without plugins link: an input with no ref follows its
    # upstream default branch, and the pinned ones say so at their line
    agent-skills = {
      url = "github:addyosmani/agent-skills";
      flake = false;
    };
    caveman = {
      url = "github:JuliusBrussee/caveman";
      flake = false;
    };
    # prebuilt: its semantic search bundles onnxruntime, which cargo fetches at build time
    claude-history-darwin = {
      url = "https://github.com/raine/claude-history/releases/download/v0.1.76/claude-history-darwin-arm64.tar.gz";
      flake = false;
    };
    claude-history-linux = {
      url = "https://github.com/raine/claude-history/releases/download/v0.1.76/claude-history-linux-amd64.tar.gz";
      flake = false;
    };
    # the companion skill, at the same tag as the binaries
    claude-history-src = {
      url = "github:raine/claude-history/v0.1.76";
      flake = false;
    };
    # pstack (cursor/plugins has no release tags, so it follows the default branch)
    cursor-plugins = {
      url = "github:cursor/plugins";
      flake = false;
    };
    darwin = {
      url = "github:nix-darwin/nix-darwin/master";
      inputs = {
        nixpkgs = {
          follows = "nixpkgs";
        };
      };
    };
    # source; nixpkgs `deja` is an unrelated zsh tool
    deja-vu = {
      url = "github:vshulcz/deja-vu/v0.22.1";
      flake = false;
    };
    # determinate (nix-darwin module for Determinate Nix)
    # no nixpkgs follows: upstream advises against it (FlakeHub Cache misses)
    determinate = {
      url = "https://flakehub.com/f/DeterminateSystems/determinate/3";
    };
    ecc = {
      url = "github:affaan-m/ECC";
      flake = false;
    };
    # rust toolchain
    fenix = {
      url = "github:nix-community/fenix/main";
      inputs = {
        nixpkgs = {
          follows = "nixpkgs";
        };
      };
    };
    # local voice dictation; nixpkgs must be followed or its glibc is too old
    # for the system's Vulkan driver
    hex = {
      url = "github:anomalyco/hex/v3.5.2";
      inputs = {
        home-manager = {
          follows = "home-manager";
        };
        nixpkgs = {
          follows = "nixpkgs";
        };
      };
    };
    home-manager = {
      url = "github:nix-community/home-manager/master";
      inputs = {
        nixpkgs = {
          follows = "nixpkgs";
        };
      };
    };
    # a research skill every agent cli reads
    imozuru = {
      url = "github:MaryCache/imozuru";
      flake = false;
    };
    lanzaboote = {
      url = "github:nix-community/lanzaboote/master";
      inputs = {
        nixpkgs = {
          follows = "nixpkgs";
        };
      };
    };
    # llm-agents (agent CLIs and related packages)
    # no nixpkgs follows: it would miss the numtide binary cache
    llm-agents = {
      url = "github:numtide/llm-agents.nix";
    };
    # the fcitx5 addon is built against this repo's fcitx5; the core stays prebuilt
    nix-meltype = {
      url = "github:aster-void/nix-meltype";
      inputs = {
        nixpkgs = {
          follows = "nixpkgs";
        };
      };
    };
    nixos-hardware = {
      url = "github:NixOS/nixos-hardware/master";
      inputs = {
        nixpkgs = {
          follows = "nixpkgs";
        };
      };
    };
    nixos-wsl = {
      url = "github:nix-community/NixOS-WSL/main";
      inputs = {
        nixpkgs = {
          follows = "nixpkgs";
        };
      };
    };
    nixpkgs = {
      url = "github:nixos/nixpkgs/nixos-unstable";
    };
    openclaw = {
      url = "github:openclaw/nix-openclaw";
      inputs = {
        home-manager = {
          follows = "home-manager";
        };
        nix-openclaw-tools = {
          inputs = {
            nixpkgs = {
              follows = "nixpkgs";
            };
          };
        };
        nixpkgs = {
          follows = "nixpkgs";
        };
      };
    };
    ponytail = {
      url = "github:DietrichGebert/ponytail";
      flake = false;
    };
    # the reverse-engineering skill; it follows the rea default branch, like the mcp server
    rea = {
      url = "github:morluto/rea";
      flake = false;
    };
    sops-nix = {
      url = "github:Mic92/sops-nix/master";
      inputs = {
        nixpkgs = {
          follows = "nixpkgs";
        };
      };
    };
    superpowers = {
      url = "github:obra/superpowers";
      flake = false;
    };
    taste-skill = {
      url = "github:Leonxlnx/taste-skill";
      flake = false;
    };
    treefmt-nix = {
      url = "github:numtide/treefmt-nix/main";
      inputs = {
        nixpkgs = {
          follows = "nixpkgs";
        };
      };
    };
    ui-ux-pro-max = {
      url = "github:nextlevelbuilder/ui-ux-pro-max-skill";
      flake = false;
    };
    # the skill every agent cli reads; claude installs it as a plugin
    yomiyasu = {
      url = "github:nanaism/yomiyasu";
      flake = false;
    };
  };
  outputs =
    inputs:
    let
      # import outputs configurations
      outputs = import ./outputs inputs;
    in
    {
      # apps
      inherit (outputs) apps;
      # darwin
      darwinConfigurations = outputs.darwin;
      # formatter
      inherit (outputs) formatter;
      # home-manager
      homeConfigurations = outputs.home-manager;
      # nixos
      nixosConfigurations = outputs.nixos;
    };
}
