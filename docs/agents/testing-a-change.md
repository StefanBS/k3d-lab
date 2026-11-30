# Testing a change on the Lab

How to prove a branch works, and how to leave the Host afterwards. Every command here was run as written on 2026-10-10.

## The test is a debugging run

- **`mise run up --debug` on a fresh Lab is the test of a change.** It builds everything in Git, the Demos included. A bare `mise run up` only builds, without the Demos: it runs no check. Push the branch first, since ArgoCD builds from what's pushed. The build took 8 to 10 minutes.
- **`mise run track --debug` tests a change on a running Lab,** without the rebuild. It tests the Lab as it is: on a Lab without its Demos, `verify` skips their checks and says so. `mise run demos on` adds them first.
- **Run either in the background and read its log as it goes**, such as `mise run up --debug >"$log" 2>&1 &`. Edit no script while it runs (`docs/agents/shell.md`).

## Rebuilding a Lab that's in use

A rebuild needs no asking first. Leave the Host as it was:

1. Note whether the GPU Node is Joined: `kubectl --context k3d-lab get nodes` lists it beside the two k3d Nodes.
2. While it's Joined, check ComfyUI is idle: `curl -s https://comfyui.lab.localhost/queue` prints `{"queue_running": [], "queue_pending": []}`. With a job running or pending, wait for it, or ask.
3. `mise run down`, which takes a Joined GPU Node back, then `mise run up --debug`.
4. `mise run gpu:join` if the GPU Node was Joined.
5. `mise run track main` when the branch changes no manifest. The Lab otherwise tracks a branch that the merge deletes.

## Making a run fail on purpose

For a change to what `up` or `track` print when k3s restarts or a wait times out. `track` reaches both in minutes, without a rebuild.

- **A run that succeeds after a k3s restart:** start `mise run track <another branch>`, so the root Application is behind for some seconds, and run `docker restart -t 5 k3d-lab-server-0` once it logs "Waiting for the root Application". That wait outlasts an API that doesn't answer.
- **A run that times out:** as above, then `docker stop -t 1 k3d-lab-server-0` once it logs "Waiting for the ApplicationSets". It fails after 5 minutes. `docker start k3d-lab-server-0` afterwards; the Server keeps its address.
- **Whether a run recorded or ran checks:** sample `pgrep -x -l 'below|chainsaw'` while it runs. A regular run shows neither.
- **Wait for the Lab between runs:** `until kubectl --context k3d-lab get --raw /readyz --request-timeout=5s >/dev/null 2>&1; do sleep 2; done`.

## Making lint fail on purpose

For a new lint rule: prove it fails on what it forbids.

A rule is proven by its failing fixture in `scripts/tests/`, which `mise run lint` runs. That holds for one that judges only Git's files, such as one about component.yaml in `components_problems` (`scripts/lib/components.sh`), and for one that needs a render: lint renders with helm or kustomize, and a function in `scripts/lib/renders.sh` judges the render, so its fixture is a hand-written render, such as an HTTPRoute in a Wave's component.

Breaking the Lab's own files shows a rule wired into lint. **Commit first:** `git restore <file>` discards every uncommitted edit to the file, not only the one made to break it.

A component in a Wave that renders an HTTPRoute: `echo 'wave: controllers' >>platform/hubble/component.yaml; mise run lint; git restore platform/hubble/component.yaml` prints `FAIL  platform/hubble is in a Wave, but renders an HTTPRoute, which can't be Healthy before the Gateway is installed`, and fails.

A Platform fact renamed in `PLATFORM_FACTS` (`scripts/lib/platform-facts.sh`) leaves verify's checks reading a variable `verify.sh` no longer exports. Lint finds it without a Lab: `sed -i 's/\[hubble.host\]/[hubble.name]/' scripts/lib/platform-facts.sh; mise run lint; git restore scripts/lib/platform-facts.sh` prints `FAIL  verify/hubble-healthy/chainsaw-test.yaml:<line> reads PLATFORM_FACT_HUBBLE_HOST, which verify.sh doesn't export`, and the same for `verify/lib/sso-login.sh`, `verify/lib/rollouts-login.sh` and `verify/lib/grafana-login.sh`, and fails.
