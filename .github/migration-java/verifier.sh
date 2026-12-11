#!/usr/bin/env bash
# Compile et teste l'application (VERIFICATION). En cas d'échec d'une migration
# majeure, applique l'adaptation qui correspond à l'erreur, l'enregistre dans un
# commit, puis recommence (10 essais au plus) :
# 1. une bibliothèque exige un compileSdk plus récent -> compileSdk relevé ;
# 2. une bibliothèque exige un minSdk plus récent -> minSdk relevé ;
# 3. le Kotlin du build ne connaît pas la version de Java visée -> plugin Kotlin
#    (KGP) à sa dernière version stable ;
# 4. autre erreur, plugin Android ou Gradle pas à jour -> outillage.sh ;
# 5. échec réseau probable -> nouvel essai, une fois.
# Lancé depuis la racine du dépôt. Variables : TYPE (majeure ou mineure),
# VERIFICATION, MODULE, AGP, GRADLE, AGP_VISE, GRADLE_VISE, REVISION, RUNNER_TEMP.
# Sortie 0 si tout passe. Résumé des adaptations dans $RUNNER_TEMP/adaptations.md ;
# $RUNNER_TEMP/outillage-fait existe si le plugin Android et Gradle ont été montés.
set -eo pipefail
dossier=$(cd "$(dirname "$0")" && pwd)
. "$dossier/commun.sh"
journal="$RUNNER_TEMP/verif.log"
touch "$RUNNER_TEMP/adaptations.md"
agp=$AGP
gradle=$GRADLE
reseau_essaye=non

# Commit d'une adaptation, avec l'outillage en place (lu par la recherche de version
# pour savoir si un brouillon mérite un nouvel essai).
valider() {
  git add -A
  git commit -q -F - <<EOF
$1

Outillage : plugin Android $agp, Gradle $gradle, bot $REVISION
EOF
  git show --stat --format='%s' HEAD
}

# Version du plugin Kotlin déclarée dans le projet (vide : celle du plugin Android).
kotlin_declare() {
  cat build.gradle* settings.gradle* 2> /dev/null \
    | grep -oE "org\.jetbrains\.kotlin[a-z.-]*['\"][ )]*version[ (]*['\"][^'\"]+|kotlin-gradle-plugin:[^'\"]+" \
    | grep -oE "[0-9][^'\"]*$" | head -n 1 || true
}

# Plugin Kotlin à sa dernière version stable : versions déclarées remplacées, ou
# classpath ajouté au buildscript du build.gradle racine (méthode indiquée par Google
# pour le Kotlin intégré au plugin Android 9), avec Maven Central pour le résoudre.
monter_kotlin() {
  local kgp actuel racine
  kgp=$(derniere_stable https://repo.maven.apache.org/maven2 org.jetbrains.kotlin kotlin-gradle-plugin)
  actuel=$(kotlin_declare)
  [ -n "$kgp" ] && [ "$kgp" != "$actuel" ] || return 1
  if [ -n "$actuel" ]; then
    for f in build.gradle* settings.gradle*; do
      [ -f "$f" ] || continue
      sed -i -E \
        -e "s/(org\.jetbrains\.kotlin[a-z.-]*['\"][ )]*version[ (]*['\"])[^'\"]+/\1$kgp/g" \
        -e "s/(kotlin-gradle-plugin:)[^'\"]+/\1$kgp/g" "$f"
    done
    if [ -f gradle/libs.versions.toml ]; then
      sed -i -E "s/^(kotlin[[:space:]]*=[[:space:]]*\")[^\"]+/\1$kgp/" gradle/libs.versions.toml
    fi
  else
    racine=$(ls build.gradle build.gradle.kts 2> /dev/null | head -n 1)
    [ -n "$racine" ] || return 1
    local classpath="classpath 'org.jetbrains.kotlin:kotlin-gradle-plugin:$kgp'"
    [[ "$racine" == *.kts ]] && classpath="classpath(\"org.jetbrains.kotlin:kotlin-gradle-plugin:$kgp\")"
    if grep -qE '^buildscript[[:space:]]*\{' "$racine"; then
      sed -i -E "0,/^buildscript[[:space:]]*\{/s//&\n    repositories {\n        mavenCentral()\n    }\n    dependencies {\n        $classpath\n    }/" "$racine"
    else
      # Le bloc buildscript doit précéder le bloc plugins.
      awk -v cp="$classpath" '
        !fait && !/^[[:space:]]*(\/\/|\/\*|\*|$)/ {
          print "buildscript {"
          print "    repositories {"; print "        mavenCentral()"; print "    }"
          print "    dependencies {"; print "        " cp; print "    }"
          print "}"; print ""; fait = 1
        }
        { print }' "$racine" > "$RUNNER_TEMP/racine" && cat "$RUNNER_TEMP/racine" > "$racine"
    fi
  fi
  echo "- Plugin Kotlin (KGP) ${actuel:+de $actuel }à $kgp : ${actuel:-le Kotlin intégré au plugin Android} ne connaissait pas la version de Java visée." \
    >> "$RUNNER_TEMP/adaptations.md"
  echo "Plugin Kotlin : ${actuel:-version du plugin Android} -> $kgp"
}

for essai in $(seq 1 10); do
  echo "::group::Vérification, essai $essai"
  if $VERIFICATION 2>&1 | tee "$journal"; then
    echo "::endgroup::"
    exit 0
  fi
  echo "::endgroup::"

  if [ "$TYPE" = majeure ]; then
    requis=$(grep -oE 'compile against version [0-9]+ or later' "$journal" | grep -oE '[0-9]+' | sort -n | tail -n 1 || true)
    if [ -n "$requis" ] && monter_compile_sdk "$requis" "exigé par une dépendance à la compilation"; then
      valider "Monte compileSdk à $requis"
      continue
    fi

    requis=$(grep -oE 'minSdkVersion [0-9]+ cannot be smaller than version [0-9]+' "$journal" | grep -oE '[0-9]+$' | sort -n | tail -n 1 || true)
    if [ -n "$requis" ] && monter_min_sdk "$requis" "exigé par une dépendance"; then
      valider "Monte minSdk à $requis"
      continue
    fi

    if grep -qE 'Unknown Kotlin JVM target|incompatible version of Kotlin|Kotlin metadata' "$journal" && monter_kotlin; then
      valider "Monte le plugin Kotlin à $(kotlin_declare)"
      continue
    fi

    if [ ! -e "$RUNNER_TEMP/outillage-fait" ] && { [ "$agp" != "$AGP_VISE" ] || [ "$gradle" != "$GRADLE_VISE" ]; }; then
      bash "$dossier/outillage.sh"
      agp=$AGP_VISE
      gradle=$GRADLE_VISE
      touch "$RUNNER_TEMP/outillage-fait"
      titre="Met à jour le plugin Android de $AGP à $AGP_VISE et Gradle de $GRADLE à $GRADLE_VISE"
      grep -q AndroidX "$RUNNER_TEMP/adaptations.md" && titre="$titre, passe à AndroidX"
      valider "$titre"
      continue
    fi
  fi

  if [ "$reseau_essaye" = non ] \
      && grep -qE 'Could not (resolve|download|GET|HEAD)|Connection reset|Read timed out|Connect timed out|Downloading .* failed' "$journal"; then
    reseau_essaye=oui
    echo "::warning::Échec réseau probable pendant la vérification : nouvel essai."
    continue
  fi
  exit 1
done
exit 1
