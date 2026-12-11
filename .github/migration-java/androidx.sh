#!/usr/bin/env bash
# Passe une application Android des bibliothèques android.support à AndroidX,
# avec les tables de correspondance officielles de Google :
# - dépendances com.android.support… / android.arch… -> androidx…, à la version la
#   plus récente qui accepte le minSdk de l'application (le minSdk n'est jamais relevé) ;
# - noms de classes dans le code, les manifestes, les ressources et les scripts Gradle ;
# - android.useAndroidX=true dans gradle.properties ;
# - compileSdk relevé si une bibliothèque choisie l'exige.
# Lancé depuis la racine du dépôt. Variables : MODULE (module de l'application),
# RUNNER_TEMP (dossier de travail, facultatif). Écrit un résumé dans $RUNNER_TEMP/androidx.md.
set -eo pipefail

tmp=${RUNNER_TEMP:-$(mktemp -d)}
resume="$tmp/androidx.md"
: > "$resume"
telecharger() { curl -fsSL --proto '=https' --retry 5 --retry-all-errors "$@"; }
correspondances=https://developer.android.com/static/topic/libraries/support-library/downloads
maven=https://dl.google.com/dl/android/maven2

scripts=$(ls build.gradle* settings.gradle* ./*/build.gradle* 2>/dev/null | sed 's#^\./##' || true)
anciennes=$(cat $scripts | grep -oE "['\"](com\.android\.support[a-z.]*|android\.arch[a-z.]*):[A-Za-z0-9_.-]+:[^'\"]+['\"]" \
  | tr -d "'\"" | sort -u || true)
if [ -z "$anciennes" ] && ! git grep -qE 'android\.support\.|android\.arch\.' -- '*.java' '*.kt' '*.xml'; then
  echo "Pas de bibliothèque android.support : rien à faire pour AndroidX."
  exit 0
fi

telecharger -o "$tmp/artefacts.csv" "$correspondances/androidx-artifact-mapping.csv"
telecharger -o "$tmp/classes.csv" "$correspondances/androidx-class-mapping.csv"

min_sdk=$(cat "$MODULE"/build.gradle* | grep -oE 'minSdk(Version)?[ =(]*[0-9]+' | grep -oE '[0-9]+$' | head -n 1 || true)
min_sdk=${min_sdk:-1}
compile_sdk_requis=0

# Version la plus récente (parmi les 20 dernières stables) qui accepte min_sdk.
# Affiche "version minCompileSdk", ou rien si aucune ne convient.
choisir_version() {
  local chemin v ms cs
  chemin="$maven/$(echo "$1" | tr . /)/$2"
  for v in $(telecharger "$chemin/maven-metadata.xml" | grep -oE '<version>[0-9]+\.[0-9]+\.[0-9]+</version>' \
      | sed -E 's#</?version>##g' | sort -rV | head -n 20); do
    # Sans --retry-all-errors : une bibliothèque Java n'a pas d'AAR (404 tout de suite).
    if curl -fsSL --proto '=https' --retry 3 -o "$tmp/lib.aar" "$chemin/$v/$2-$v.aar" 2> /dev/null; then
      ms=$(unzip -p "$tmp/lib.aar" AndroidManifest.xml 2> /dev/null | grep -oE 'minSdkVersion="[0-9]+"' | grep -oE '[0-9]+' | head -n 1 || true)
      cs=$(unzip -p "$tmp/lib.aar" META-INF/com/android/build/gradle/aar-metadata.properties 2> /dev/null \
        | grep -oE '^minCompileSdk=[0-9]+' | cut -d= -f2 || true)
      [ "${ms:-1}" -le "$min_sdk" ] || continue
      echo "$v ${cs:-0}"
    else
      echo "$v 0"
    fi
    return
  done
}

echo "- Passage à AndroidX (tables de correspondance de Google), versions compatibles avec minSdk $min_sdk :" >> "$resume"
for ancienne in $anciennes; do
  ga=${ancienne%:*}
  version=${ancienne##*:}
  nouvelle=$(grep -F "$ga," "$tmp/artefacts.csv" | tr -d '\r' | awk -F, -v ga="$ga" '$1 == ga { print $2 }' || true)
  if [ -z "$nouvelle" ]; then
    echo "::warning::Pas d'équivalent AndroidX connu pour $ga."
    echo "  - \`$ga\` : pas d'équivalent AndroidX connu, laissé tel quel" >> "$resume"
    continue
  fi
  choix=$(choisir_version "${nouvelle%%:*}" "${nouvelle##*:}")
  if [ -z "$choix" ]; then
    echo "::warning::Aucune version de $nouvelle n'accepte minSdk $min_sdk."
    echo "  - \`$ga\` : aucune version de \`$nouvelle\` n'accepte minSdk $min_sdk, laissé tel quel" >> "$resume"
    continue
  fi
  v=${choix% *}
  cs=${choix#* }
  [ "$cs" -gt "$compile_sdk_requis" ] && compile_sdk_requis=$cs
  motif=$(printf '%s' "$ancienne" | sed 's/[.[\*^$/#]/\\&/g')
  for f in $scripts; do
    sed -i -E "s#(['\"])$motif(['\"])#\1$nouvelle:$v\2#g" "$f"
  done
  echo "Dépendance : $ancienne -> $nouvelle:$v"
  echo "  - \`$ancienne\` → \`$nouvelle:$v\`" >> "$resume"
done

# Noms de classes : les plus longs d'abord, pour ne pas couper un nom plus précis.
tail -n +2 "$tmp/classes.csv" | tr -d '\r' | awk -F, 'NF == 2 && $1 != "" { print length($1) "\t" $1 "\t" $2 }' \
  | sort -rn | cut -f2,3 \
  | while IFS=$'\t' read -r ancien nouveau; do
      printf 's/\\b%s\\b/%s/g\n' "$(printf '%s' "$ancien" | sed 's/[.]/\\./g')" "$nouveau"
    done > "$tmp/classes.sed"
fichiers=$(git grep -lE 'android\.support\.|android\.arch\.' -- '*.java' '*.kt' '*.xml' '*.gradle' '*.kts' '*.pro' || true)
for f in $fichiers; do
  sed -i -f "$tmp/classes.sed" "$f"
  echo "Classes renommées : $f"
done
[ -n "$fichiers" ] && echo "  - noms de classes \`android.support.*\` remplacés par \`androidx.*\` dans : $(echo $fichiers | sed 's/ /, /g')" >> "$resume"

# AndroidX activé.
if grep -q '^android\.useAndroidX=' gradle.properties 2> /dev/null; then
  sed -i -E 's/^android\.useAndroidX=.*/android.useAndroidX=true/' gradle.properties
else
  # Retour à la ligne final manquant : on l'ajoute avant la nouvelle propriété.
  [ -s gradle.properties ] && [ -n "$(tail -c 1 gradle.properties)" ] && echo >> gradle.properties
  echo 'android.useAndroidX=true' >> gradle.properties
fi
echo "  - \`android.useAndroidX=true\` dans \`gradle.properties\`" >> "$resume"

# compileSdk exigé par les bibliothèques choisies (jamais abaissé).
actuel=$(cat "$MODULE"/build.gradle* | grep -oE 'compileSdk(Version)?[ =(]*[0-9]+' | grep -oE '[0-9]+$' | head -n 1 || true)
if [ -n "$actuel" ] && [ "$compile_sdk_requis" -gt "$actuel" ]; then
  sed -i -E "s/(compileSdk(Version)?[ =(]*)$actuel\b/\1$compile_sdk_requis/" "$MODULE"/build.gradle*
  echo "compileSdk : $actuel -> $compile_sdk_requis"
  echo "  - \`compileSdk\` de $actuel à $compile_sdk_requis, exigé par les bibliothèques AndroidX (\`targetSdk\` et \`minSdk\` inchangés)" >> "$resume"
fi
