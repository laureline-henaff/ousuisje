#!/usr/bin/env bash
# Passe une application Android des bibliothèques android.support à AndroidX,
# avec les tables de correspondance officielles de Google :
# - dépendances com.android.support… / android.arch… -> androidx…, à leur dernière
#   version stable ;
# - minSdk et compileSdk relevés si ces versions l'exigent (jamais abaissés) ;
# - noms de classes dans le code, les manifestes, les ressources et les scripts Gradle ;
# - android.useAndroidX=true dans gradle.properties.
# Lancé depuis la racine du dépôt. Variables : MODULE, RUNNER_TEMP.
# N'enregistre rien dans Git ; note les changements dans $RUNNER_TEMP/adaptations.md.
set -eo pipefail
dossier=$(cd "$(dirname "$0")" && pwd)
. "$dossier/commun.sh"
RUNNER_TEMP=${RUNNER_TEMP:-$(mktemp -d)}
resume="$RUNNER_TEMP/adaptations.md"
correspondances=https://developer.android.com/static/topic/libraries/support-library/downloads
maven=https://dl.google.com/dl/android/maven2

scripts=$(ls build.gradle* settings.gradle* ./*/build.gradle* 2> /dev/null | sed 's#^\./##' || true)
anciennes=$(cat $scripts | grep -oE "['\"](com\.android\.support[a-z.]*|android\.arch[a-z.]*):[A-Za-z0-9_.-]+:[^'\"]+['\"]" \
  | tr -d "'\"" | sort -u || true)
if [ -z "$anciennes" ] && ! git grep -qE 'android\.support\.|android\.arch\.' -- '*.java' '*.kt' '*.xml'; then
  echo "Pas de bibliothèque android.support : rien à faire pour AndroidX."
  exit 0
fi

telecharger -o "$RUNNER_TEMP/artefacts.csv" "$correspondances/androidx-artifact-mapping.csv"
telecharger -o "$RUNNER_TEMP/classes.csv" "$correspondances/androidx-class-mapping.csv"

min_sdk_requis=0
compile_sdk_requis=0
echo "- Passage d'\`android.support\` à AndroidX (tables de correspondance de Google) :" >> "$resume"
for ancienne in $anciennes; do
  ga=${ancienne%:*}
  nouvelle=$(grep -F "$ga," "$RUNNER_TEMP/artefacts.csv" | tr -d '\r' | awk -F, -v ga="$ga" '$1 == ga { print $2 }' | head -n 1 || true)
  if [ -z "$nouvelle" ]; then
    echo "::warning::Pas d'équivalent AndroidX connu pour $ga."
    echo "  - \`$ga\` : pas d'équivalent AndroidX connu, laissé tel quel" >> "$resume"
    continue
  fi
  groupe=${nouvelle%%:*}
  artefact=${nouvelle##*:}
  v=$(derniere_stable "$maven" "$groupe" "$artefact")
  # minSdk et compileSdk exigés par l'AAR (une bibliothèque Java n'a pas d'AAR : 404 tout de suite).
  chemin="$maven/$(echo "$groupe" | tr . /)/$artefact/$v/$artefact-$v.aar"
  if curl -fsSL --proto '=https' --retry 3 -o "$RUNNER_TEMP/lib.aar" "$chemin" 2> /dev/null; then
    ms=$(unzip -p "$RUNNER_TEMP/lib.aar" AndroidManifest.xml 2> /dev/null | grep -oE 'minSdkVersion="[0-9]+"' | grep -oE '[0-9]+' | head -n 1 || true)
    cs=$(unzip -p "$RUNNER_TEMP/lib.aar" META-INF/com/android/build/gradle/aar-metadata.properties 2> /dev/null \
      | grep -oE '^minCompileSdk=[0-9]+' | cut -d= -f2 || true)
    [ "${ms:-0}" -gt "$min_sdk_requis" ] && min_sdk_requis=$ms
    [ "${cs:-0}" -gt "$compile_sdk_requis" ] && compile_sdk_requis=$cs
  fi
  motif=$(printf '%s' "$ancienne" | sed 's/[.[\*^$/#]/\\&/g')
  for f in $scripts; do
    sed -i -E "s#(['\"])$motif(['\"])#\1$nouvelle:$v\2#g" "$f"
  done
  echo "Dépendance : $ancienne -> $nouvelle:$v"
  echo "  - \`$ancienne\` → \`$nouvelle:$v\`" >> "$resume"
done

# Noms de classes : les plus longs d'abord, pour ne pas couper un nom plus précis.
tail -n +2 "$RUNNER_TEMP/classes.csv" | tr -d '\r' | awk -F, 'NF == 2 && $1 != "" { print length($1) "\t" $1 "\t" $2 }' \
  | sort -rn | cut -f2,3 \
  | while IFS=$'\t' read -r ancien nouveau; do
      printf 's/\\b%s\\b/%s/g\n' "$(printf '%s' "$ancien" | sed 's/[.]/\\./g')" "$nouveau"
    done > "$RUNNER_TEMP/classes.sed"
fichiers=$(git grep -lE 'android\.support\.|android\.arch\.' -- '*.java' '*.kt' '*.xml' '*.gradle' '*.kts' '*.pro' || true)
for f in $fichiers; do
  sed -i -f "$RUNNER_TEMP/classes.sed" "$f"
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

monter_min_sdk "$min_sdk_requis" "exigé par les bibliothèques AndroidX" || true
monter_compile_sdk "$compile_sdk_requis" "exigé par les bibliothèques AndroidX" || true
