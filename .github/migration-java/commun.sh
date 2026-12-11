# Fonctions communes aux scripts du bot de migration Java (à charger avec « . »).
# Variables : MODULE (module de l'application), RUNNER_TEMP (dossier de travail).

telecharger() { curl -fsSL --proto '=https' --retry 5 --retry-all-errors "$@"; }

# Dernière version stable (x.y.z) d'un artefact, d'après les métadonnées Maven d'un dépôt.
derniere_stable() { # dépôt groupe artefact
  telecharger "$1/$(echo "$2" | tr . /)/$3/maven-metadata.xml" \
    | grep -oE '<version>[0-9]+\.[0-9]+\.[0-9]+</version>' | sed -E 's#</?version>##g' | sort -V | tail -n 1
}

# Valeur d'un réglage SDK du module (compileSdk, minSdk, targetSdk), avec ou sans « Version ».
valeur_sdk() {
  cat "$MODULE"/build.gradle* | grep -oE "$1(Version)?[ =(]*[0-9]+" | grep -oE '[0-9]+$' | head -n 1 || true
}

# Change un réglage SDK du module : changer_sdk nom ancienne nouvelle.
changer_sdk() {
  sed -i -E "s/($1(Version)?[ =(]*)$2\b/\1$3/" "$MODULE"/build.gradle*
}

# Nom commercial d'un niveau d'API Android.
version_android() {
  case $1 in
    21) echo 5.0 ;; 22) echo 5.1 ;; 23) echo 6.0 ;; 24) echo 7.0 ;; 25) echo 7.1 ;;
    26) echo 8.0 ;; 27) echo 8.1 ;; 28) echo 9 ;; 29) echo 10 ;; 30) echo 11 ;;
    31) echo 12 ;; 32) echo 12L ;; 33) echo 13 ;; 34) echo 14 ;; 35) echo 15 ;;
    36) echo 16 ;; 37) echo 17 ;; *) echo "API $1" ;;
  esac
}

# Recopie minSdk, targetSdk et compileSdk dans le tableau du README, s'il existe.
maj_readme_sdk() {
  [ -f README.md ] || return 0
  local min cible compilation
  min=$(valeur_sdk minSdk)
  cible=$(valeur_sdk targetSdk)
  compilation=$(valeur_sdk compileSdk)
  [ -n "$min" ] && sed -i -E "s/^(\| SDK minimum \| ).*( \|)$/\1$min (Android $(version_android "$min"))\2/" README.md
  if [ -n "$cible" ] && [ -n "$compilation" ]; then
    local valeur=$cible
    [ "$cible" = "$compilation" ] || valeur="$cible / $compilation"
    sed -i -E "s#^(\| SDK cible / compilation \| ).*( \|)\$#\1$valeur\2#" README.md
  fi
  return 0
}

# Relève minSdk (jamais abaissé) et note la raison dans $RUNNER_TEMP/adaptations.md.
monter_min_sdk() { # nouveau raison
  local actuel
  actuel=$(valeur_sdk minSdk)
  [ -n "$actuel" ] && [ "$1" -gt "$actuel" ] || return 1
  changer_sdk minSdk "$actuel" "$1"
  maj_readme_sdk
  echo "- \`minSdk\` de $actuel à $1 ($2) : l'application ne s'installe plus avant Android $(version_android "$1")." \
    >> "$RUNNER_TEMP/adaptations.md"
  echo "minSdk : $actuel -> $1"
}

# Relève compileSdk (jamais abaissé) et note la raison.
monter_compile_sdk() { # nouveau raison
  local actuel
  actuel=$(valeur_sdk compileSdk)
  [ -n "$actuel" ] && [ "$1" -gt "$actuel" ] || return 1
  changer_sdk compileSdk "$actuel" "$1"
  maj_readme_sdk
  echo "- \`compileSdk\` de $actuel à $1 ($2)." >> "$RUNNER_TEMP/adaptations.md"
  echo "compileSdk : $actuel -> $1"
}
