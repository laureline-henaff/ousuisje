#!/usr/bin/env bash
# Monte le plugin Android (AGP) et Gradle aux versions AGP_VISE et GRADLE_VISE, avec
# les adaptations connues :
# - plugin Android 8 et plus : namespace dans build.gradle au lieu de l'attribut
#   package du manifeste, puis passage d'android.support à AndroidX (androidx.sh) ;
# - Gradle 8 et 9 : tâche clean du modèle Android Studio et buildDir obsolète.
# Lancé depuis la racine du dépôt. Variables : AGP, GRADLE, AGP_VISE, GRADLE_VISE,
# MODULE, RUNNER_TEMP. N'enregistre rien dans Git ; note les changements dans
# $RUNNER_TEMP/adaptations.md.
set -eo pipefail
dossier=$(cd "$(dirname "$0")" && pwd)
. "$dossier/commun.sh"

echo "Passage du plugin Android $AGP à $AGP_VISE et de Gradle $GRADLE à $GRADLE_VISE."
echo "- Plugin Android de $AGP à $AGP_VISE et Gradle de $GRADLE à $GRADLE_VISE." >> "$RUNNER_TEMP/adaptations.md"

# Plugin Android : bloc plugins, classpath de buildscript ou catalogue de versions.
for f in build.gradle* settings.gradle*; do
  [ -f "$f" ] || continue
  sed -i -E \
    -e "s/(com\.android\.(application|library|test|dynamic-feature)['\"][ )]*version[ (]*['\"])[^'\"]+/\1$AGP_VISE/g" \
    -e "s/(com\.android\.tools\.build:gradle:)[^'\"]+/\1$AGP_VISE/g" "$f"
done
if [ -f gradle/libs.versions.toml ]; then
  sed -i -E "s/^((agp|androidGradlePlugin|android-gradle-plugin)[[:space:]]*=[[:space:]]*\")[^\"]+/\1$AGP_VISE/" gradle/libs.versions.toml
fi

# Gradle : adresse de la distribution et somme de contrôle éventuelle.
props=gradle/wrapper/gradle-wrapper.properties
sed -i -E "s#(distributionUrl=.*/gradle-)[^-]+(-(bin|all)\.zip)#\1$GRADLE_VISE\2#" "$props"
if grep -q '^distributionSha256Sum=' "$props"; then
  zip=$(grep -oE 'gradle-[^/]+-(bin|all)\.zip' "$props")
  somme=$(telecharger "https://services.gradle.org/distributions/$zip.sha256")
  sed -i -E "s/^distributionSha256Sum=.*/distributionSha256Sum=$somme/" "$props"
fi

# Gradle 8 et 9 : tâche clean du modèle Android Studio et buildDir obsolète.
for f in build.gradle*; do
  [ -f "$f" ] || continue
  sed -i -E \
    -e "s/^task clean\(type: Delete\)/tasks.register('clean', Delete)/" \
    -e 's/rootProject\.buildDir/rootProject.layout.buildDirectory/g' "$f"
done

if [ "${AGP_VISE%%.*}" -ge 8 ]; then
  # Namespace dans build.gradle, plus d'attribut package dans le manifeste.
  for manifeste in */src/main/AndroidManifest.xml; do
    [ -f "$manifeste" ] || continue
    module=${manifeste%%/*}
    script=$(ls "$module"/build.gradle* 2> /dev/null | head -n 1 || true)
    paquet=$(grep -oE 'package="[^"]+"' "$manifeste" | head -n 1 | cut -d'"' -f2 || true)
    [ -n "$script" ] && [ -n "$paquet" ] || continue
    if ! grep -qE '^[[:space:]]*namespace[[:space:]=]' "$script"; then
      if [[ "$script" == *.kts ]]; then ligne="    namespace = \"$paquet\""; else ligne="    namespace '$paquet'"; fi
      sed -i -E "0,/^android[[:space:]]*\{/s//&\n$ligne/" "$script"
    fi
    # -z : l'attribut est souvent seul sur sa ligne, on retire aussi le retour à la ligne qui le précède.
    sed -i -z -E 's/[[:space:]]+package="[^"]*"//' "$manifeste"
    echo "- \`namespace '$paquet'\` dans \`$script\` au lieu de l'attribut \`package\` du manifeste." >> "$RUNNER_TEMP/adaptations.md"
  done

  # Les bibliothèques android.support ne passent plus (namespaces en double) : AndroidX.
  bash "$dossier/androidx.sh"
fi
maj_readme_sdk
