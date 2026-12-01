#!/usr/bin/env bats
# The Composition (scripts/lib/composition.sh): the Lab's own gitops chart, rendered with
# component folders of fixtures, so a change to the ApplicationSets' selectors shows here.

setup() {
  # shellcheck source=../lib/composition.sh
  source "$BATS_TEST_DIRNAME/../lib/composition.sh"
  load lab
  LAB_ROOT=$BATS_TEST_TMPDIR/repo
  mkdir -p "$LAB_ROOT"
  cp -r "$BATS_TEST_DIRNAME/../../gitops" "$LAB_ROOT/gitops"
  # Its Features and Waves, so the fixtures don't follow the Lab's own.
  yq -i '.features = ["observability", "gpu"] | .platformWaves = ["crds", "controllers"]' \
    "$LAB_ROOT/gitops/values.yaml"
}

# component <group>/<name> [<field: value>...]: a component folder whose component.yaml
# sets those fields.
component() {
  local file=$LAB_ROOT/$1/component.yaml
  mkdir -p "$LAB_ROOT/$1"
  printf 'namespace: %s\n' "${1##*/}" >"$file"
  shift
  (($# == 0)) || printf '%s\n' "$@" >>"$file"
}

# A component in each Wave and in none, and one in a Feature, in the Platform; and in the
# Workloads, one plain, one in a Feature, and a Demo.
lab() {
  component platform/crds 'wave: crds'
  component platform/cni 'wave: controllers'
  component platform/gateway
  component platform/grafana 'feature: observability'
  component workloads/web
  component workloads/comfyui 'feature: gpu'
  component workloads/rollouts-demo 'role: demo' 'needs: [observability]'
}

# template <sed expression>: changes the chart's ApplicationSets, as a mistake in them would.
template() { sed -i "$1" "$LAB_ROOT/gitops/templates/applicationsets.yaml"; }

# expect <want> <got>
expect() {
  [[ $2 == "$1" ]] || {
    echo "want: $1"
    echo "got:  $2"
    return 1
  }
}

@test "without its Demos: each Application by its ApplicationSet, in the root Application's order" {
  lab
  expect "platform-crds platform/crds
platform-controllers platform/cni
platform platform/gateway
platform platform/grafana
workloads workloads/comfyui
workloads workloads/web" "$(lab_applications false)"
}

@test "with its Demos, without a Feature: the Demos, and none of that Feature's components" {
  lab
  expect "platform-crds platform/crds
platform-controllers platform/cni
platform platform/gateway
workloads workloads/comfyui
workloads workloads/rollouts-demo
workloads workloads/web" "$(lab_applications true observability)"
}

@test "lab_has: whether those Applications have the component's" {
  lab
  applications=$(lab_applications false gpu)
  lab_has platform/grafana <<<"$applications"
  ! lab_has workloads/comfyui <<<"$applications"
  ! lab_has workloads/rollouts-demo <<<"$applications"
}

@test "demos other than true or false, or a chart that doesn't render: fails, saying so" {
  lab
  run lab_applications yes
  [[ $status -ne 0 && $output == "the Composition takes demos true or false, not 'yes'" ]]
  template 's/{{ \$appset.name }}/{{ .Values.missing.name }}/'
  run lab_applications false
  [[ $status -ne 0 && $output == *"the gitops chart doesn't render" ]]
}

@test "the Lab's own ApplicationSets: no problems" {
  lab
  run composition_problems
  [[ $status -eq 0 && -z $output ]]
}

@test "an ApplicationSet that keeps the Demos out even with them: names them" {
  lab
  template 's/{{- \$noDemos := and (eq \$group "workloads") (not \$.Values.demos) }}/{{- $noDemos := eq $group "workloads" }}/'
  run composition_problems
  [[ $status -eq 0 ]]
  expect "with its Demos and every Feature, a Lab lacks workloads/rollouts-demo" "$output"
}

@test "no selector for the Demos: says a Lab without them still has them" {
  lab
  template 's/{{- \$noDemos := .*/{{- $noDemos := false }}/'
  run composition_problems
  expect "without its Demos, a Lab still has workloads/rollouts-demo" "$output"
}

@test "no selector for the Features: names each component a Lab without its Feature still has" {
  lab
  template 's/{{- with \$.Values.without }}/{{- with list }}/'
  run composition_problems
  expect "without observability, a Lab still has platform/grafana
without gpu, a Lab still has workloads/comfyui" "$output"
}

@test "a Platform component in no ApplicationSet, or in two: names it" {
  lab
  # The last ApplicationSet gets the components in a Wave too, rather than those in none.
  template 's/"waves" .Values.platformWaves "operator" "NotIn"/"waves" .Values.platformWaves "operator" "In"/'
  run composition_problems
  expect "with its Demos and every Feature, a Lab lacks platform/gateway
with its Demos and every Feature, a Lab lacks platform/grafana
more than one ApplicationSet generates platform/cni
more than one ApplicationSet generates platform/crds" "$output"
}

@test "a Wave whose every component is in a Feature: names its ApplicationSet" {
  lab
  component platform/crds 'wave: crds' 'feature: observability'
  run composition_problems
  expect "the ApplicationSet platform-crds generates no Application in a Lab built without every Feature, so the root Application would wait for it forever" "$output"
}

@test "a Wave with no component, and no component in none: names both ApplicationSets" {
  component platform/cni 'wave: controllers'
  component workloads/web
  run composition_problems
  expect "the ApplicationSet platform-crds generates no Application in a Lab built without every Feature, so the root Application would wait for it forever
the ApplicationSet platform generates no Application in a Lab built without every Feature, so the root Application would wait for it forever" "$output"
}

@test "the Workloads with none at all: may be empty, so no problems" {
  component platform/crds 'wave: crds'
  component platform/cni 'wave: controllers'
  component platform/gateway
  run composition_problems
  [[ $status -eq 0 && -z $output ]]
}
