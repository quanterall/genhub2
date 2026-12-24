#!/bin/sh
# Check every Lean 4 certificate in docs/lean/certificates/ (or only the files named) with lean-check and write the
# verdicts to docs/lean/results/certificates-DATE.txt. Needs the lean-check image built from erlang-lean4
# (https://github.com/quanterall/erlang-lean4):
#   LEAN_CHECK_SRC=../erlang-lean4 sh docs/lean/certify_all.sh [audit_chain.lean ..]
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=${LEAN_CHECK_SRC:-$HERE/../../../erlang-lean4}
SRC=$(cd "$SRC" && pwd)
IMAGE=${LEAN_CHECK_IMAGE:-lean-check}
OUT="$HERE/results/certificates-$(date +%Y-%m-%d).txt"
ONLY="$*"
mkdir -p "$HERE/results"
docker run --rm --network none --memory="${LEAN_CHECK_MEMORY:-8g}" --memory-swap="${LEAN_CHECK_MEMORY:-8g}" -e ONLY="$ONLY" -v "$SRC":/src:ro -v "$HERE":/lean:ro "$IMAGE" sh -c '
  mkdir /w && cd /src && tar --exclude=./_build -cf - . | (cd /w && tar xf -) && cd /w && rebar3 compile >/dev/null 2>&1 &&
  erl -noshell -pa _build/default/lib/*/ebin -eval "
    ok = io:setopts([{encoding, unicode}]),
    {ok, _} = application:ensure_all_started(lean_check),
    Wait = fun W(0) -> timeout; W(N) -> case lean_check:status() of #{free := F} when F > 0 -> ok; _ -> timer:sleep(500), W(N - 1) end end,
    ok = Wait(3600),
    Only = string:lexemes(os:getenv(\"ONLY\", \"\"), \" \"),
    Files = [F || F <- lists:sort(filelib:wildcard(\"/lean/certificates/*.lean\")),
                  Only =:= [] orelse lists:member(filename:basename(F), Only)],
    Rs = [begin
              {ok, Src} = file:read_file(F),
              V = lean_check:check(Src, #{timeout => 3500000}),
              io:format(\"~ts: ~p in ~b ms~n\", [filename:basename(F), maps:get(status, V), maps:get(elapsed_ms, V)]),
              [io:format(\"  ~ts ~p~ts~n\", [N, S, case A of [] -> <<>>; _ -> [\" axioms \", lists:join(\", \", A)] end])
               || #{name := N, status := S} = T <- maps:get(theorems, V), A <- [maps:get(axioms, T, [])]],
              maps:get(status, V)
          end || F <- Files],
    io:format(\"~nsummary: ~b of ~b certificates valid~n\", [length([v || valid <- Rs]), length(Rs)]),
    halt()."
' | tee "$OUT"
