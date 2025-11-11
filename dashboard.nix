{
  lib,
  stdenv,
  # without v at start!
  dashboardVersion ? "8.5.3-63f7c16a",
  hash ? "sha256-CfsJWtt1Lqk7Gene4HcF7ftBE+77AQOvs5lUNNrltRU=",
  fetchFromGitHub,
  nodejs,
  pnpm,
}:
stdenv.mkDerivation (finalAttrs: {
  pname = "tidb-dashboard";
  version = dashboardVersion;
  src = fetchFromGitHub {
    owner = "pingcap";
    repo = "tidb-dashboard";
    rev = "v${dashboardVersion}";
    inherit hash;
  };

  nativeBuildInputs = [
    nodejs
    #pnpm.configHook
  ];

  pnpmInstallFlags = ["--frozen-lockfile" "--ignore-script"];
  env = {
    # nodejs 18 deprecated. Allowing usage of current nodejs
    PNPM_IGNORE_ENGINES = true;
  };
  pnpmDeps = pnpm.fetchDeps {
    inherit (finalAttrs) pname version src;
    fetcherVersion = 2;
    hash = "";
    sourceRoot = "${finalAttrs.src.name}/ui";
    inherit (finalAttrs) pnpmInstallFlags env;
    installPhase = ''
      runHook preInstall

      pwd
      ls
      ls build/source
      ls build/source/ui
      exit 1

      lockfileVersion="$(yq -r .lockfileVersion pnpm-lock.yaml)"

      export HOME=$(mktemp -d)

      # If the packageManager field in package.json is set to a different pnpm version than what is in nixpkgs,
      # any pnpm command would fail in that directory, the following disables this
      pushd ..
      pnpm config set manage-package-manager-versions false
      popd

      pnpm config set store-dir $out
      # Some packages produce platform dependent outputs. We do not want to cache those in the global store
      pnpm config set side-effects-cache false
      # As we pin pnpm versions, we don't really care about updates
      pnpm config set update-notifier false
      # Run any additional pnpm configuration commands that users provide.
      # pnpm is going to warn us about using --force
      # --force allows us to fetch all dependencies including ones that aren't meant for our host platform
      pnpm install \
          --force \
          --ignore-scripts \
          ${lib.escapeShellArgs finalAttrs.pnpmInstallFlags} \
          --registry="$NIX_NPM_REGISTRY" \
          --frozen-lockfile

      # Store newer fetcherVersion in case pnpm.configHook also needs it
      if [[ ${toString 2} -gt 1 ]]; then
        echo ${toString 2} > $out/.fetcher-version
      fi

      runHook postInstall
    '';
  };
  pnpmRoot = "ui";
})
