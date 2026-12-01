# The Composition: the Applications a Lab has, given its Demos and the Features it's built
# without. The gitops chart's ApplicationSets decide it, with the selectors on their
# generators, so this renders the chart and applies those selectors to each
# component.yaml, as ArgoCD does, rather than knowing the rules itself. Sourced by lib.sh,
# and on its own by scripts/tests/, so it sets no shell options and runs nothing when
# sourced. Every path is under LAB_ROOT.
# shellcheck shell=bash

# lab_applications <demos: true|false> [<Feature left out>...]: each Application such a
# Lab has, as "<ApplicationSet> <group>/<name>", one per line, in the root Application's
# order of its ApplicationSets. Fails, saying why on stderr, when the chart doesn't render.
lab_applications() {
  local composition
  composition=$(_composition "$@") || return
  jq -r '.[] | .name as $set | .dirs[] | "\($set) \(.)"' <<<"$composition"
}

# lab_has <group>/<name>: reads lab_applications on stdin; whether that Lab has the
# component's Application.
lab_has() { awk -v dir="$1" '$2 == dir { found = 1 } END { exit !found }'; }

# composition_problems: prints each way the ApplicationSets' selectors break what a Lab is
# built with, one per line, or nothing. With its Demos and every Feature, a Lab has every
# component once. Without its Demos, it has none of them. Without a Feature, it has none
# of its components, and all the others it has with every Feature. Without every Feature, each ApplicationSet but one
# that may be empty still generates an Application: the root Application's sync would
# otherwise wait for it forever (platform/argocd/values.yaml).
composition_problems() {
  local all every feature features=() dirs has demos left_out name
  mapfile -t features < <(yq '.features[]' "$LAB_ROOT/gitops/values.yaml")
  dirs=$(_component_fields | jq -r '.[].dir' | sort)
  all=$(_composition true) || return 0 # lint reports the render itself
  # Once each: two ApplicationSets that both generated one would fight over it.
  has=$(jq -r '.[].dirs[]' <<<"$all" | sort -u)
  comm -23 <(echo "$dirs") <(echo "$has") |
    sed 's/^/with its Demos and every Feature, a Lab lacks /'
  jq -r '.[].dirs[]' <<<"$all" | sort | uniq -d |
    sed 's/^/more than one ApplicationSet generates /'
  demos=$(_component_fields | jq -r '.[] | select(.group == "workloads" and .fields.role == "demo") | .dir')
  for name in $(_composition false | jq -r '.[].dirs[]'); do
    if grep -qxF -- "$name" <<<"$demos"; then echo "without its Demos, a Lab still has $name"; fi
  done
  for feature in "${features[@]}"; do
    left_out=$(_component_fields | jq -r --arg f "$feature" '.[] | select(.fields.feature == $f) | .dir' | sort)
    comm -3 <(comm -23 <(echo "$has") <(echo "$left_out")) \
      <(_composition true "$feature" | jq -r '.[].dirs[]' | sort -u) |
      awk -F'\t' -v f="$feature" '
        $1 != "" { print "without " f ", a Lab lacks " $1 }
        $2 != "" { print "without " f ", a Lab still has " $2 }'
  done
  every=$(_composition true "${features[@]}")
  jq -r '.[] | select((.dirs | length) == 0 and (.mayBeEmpty | not)) | .name' <<<"$every" |
    sed 's/.*/the ApplicationSet & generates no Application in a Lab built without every Feature, so the root Application would wait for it forever/'
}

# _composition <demos: true|false> [<Feature left out>...]: each ApplicationSet such a Lab
# has, in the chart's order, as a JSON array of {name, mayBeEmpty, dirs}.
_composition() {
  local demos=$1 without render
  shift
  [[ $demos == true || $demos == false ]] || {
    echo "the Composition takes demos true or false, not '$demos'" >&2
    return 1
  }
  without=$(jq -cn '$ARGS.positional' --args "$@")
  render=$(helm template gitops "$LAB_ROOT/gitops" --set "demos=$demos" --set-json "without=$without") || {
    echo "the gitops chart doesn't render" >&2
    return 1
  }
  yq ea -o json -I0 '[select(.kind == "ApplicationSet")]' <<<"$render" |
    jq -c --argjson components "$(_component_fields)" "$_COMPOSITION_JQ"
}

# Applies each ApplicationSet's selector to the components of the group its git generator
# reads, as ArgoCD matches a Kubernetes label selector: In and NotIn compare a field's
# value as text, and NotIn, like DoesNotExist, also selects a component without the field.
# shellcheck disable=SC2016 # the $s are jq's, not the shell's.
_COMPOSITION_JQ='
def matches($f):
  (.key) as $k | ($f | has($k)) as $has | (if $has then ($f[$k] | tostring) else null end) as $v |
  if .operator == "In" then $has and (.values | index($v)) != null
  elif .operator == "NotIn" then ($has | not) or (.values | index($v)) == null
  elif .operator == "Exists" then $has
  elif .operator == "DoesNotExist" then $has | not
  else error("the Composition has no rule for the selector operator \(.operator)") end;
def selected($f):
  (.matchLabels // {} | to_entries | all(.key as $k | ($f | has($k)) and ($f[$k] | tostring) == .value)) and
  (.matchExpressions // [] | all(matches($f)));
map(
  .spec.generators[0] as $g |
  ($g.git.files[0].path | split("/")[0]) as $group |
  {name: .metadata.name,
   mayBeEmpty: (.metadata.annotations["k3d-lab/may-be-empty"] == "true"),
   dirs: [$components[] | select(.group == $group) | .fields as $f |
     select(($g.selector // {}) | selected($f)) | .dir]})'

# _component_fields: every component folder, as a JSON array of {dir, group, fields}, its
# fields being its component.yaml.
_component_fields() {
  local files=()
  (cd "$LAB_ROOT" && shopt -s nullglob && files=({platform,workloads}/*/component.yaml) &&
    if ((${#files[@]})); then
      yq -o json -I0 '{"dir": (filename | sub("/component.yaml$"; "")), "fields": .}' "${files[@]}"
    fi) | jq -sc 'map(. + {group: (.dir | split("/")[0])})'
}
