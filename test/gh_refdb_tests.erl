%% The reference bundles (gh_refdb), on a store in a temporary directory: remapping the site's bundle to gh2k's
%% mapped sketch format changes the file's layout and nothing a query sees.
-module(gh_refdb_tests).
-include_lib("eunit/include/eunit.hrl").

refdb_test_() ->
    {setup,
     fun() ->
             Dir = filename:join("/tmp", "gh-refdb-" ++ os:getpid()),
             _ = application:load(genhub2),
             ok = application:set_env(genhub2, data_dir, Dir),
             Dir
     end,
     fun(Dir) -> file:del_dir_r(Dir) end,
     [fun remap_keeps_every_answer/0]}.

%% a reference set of five sequences, each long enough to sketch with K = 21
refs_fasta() ->
    [begin
         S = [lists:nth(1 + (I * 7 + J * 13) rem 4, "ACGT") || J <- lists:seq(1, 600)],
         ["> NC_00000", integer_to_list(I), ".1 reference ", integer_to_list(I), "\n", S, "\n"]
     end || I <- lists:seq(1, 5)].

remap_keeps_every_answer() ->
    Tmp = filename:join(gh_store:root(), "t"),
    ok = filelib:ensure_path(Tmp),
    Fasta = filename:join(Tmp, "refs.fasta"),
    ok = file:write_file(Fasta, refs_fasta()),
    Mapped = filename:join(Tmp, "refs.mapped"),
    _ = gh_tool:gh2k_must(["sketch", "21", "1000", Fasta, Mapped]),
    %% gh2k writes the mapped format, so the bundle to remap is the same sketches in the format before it
    Sketch = filename:join(Tmp, "refs.sketch"),
    ok = file:write_file(Sketch, as_gh2skt01(element(2, file:read_file(Mapped)))),
    Tax = filename:join(Tmp, "taxonomy.tsv"),
    ok = file:write_file(Tax, <<"accession\ttaxid\tspecies\tgenus\tfamily\torganism\n">>),
    Old = gh_refs:bundle(#{"refs.sketch" => Sketch, "refs.fasta" => Fasta, "taxonomy.tsv" => Tax}),
    Bundles = filename:join([gh_store:root(), "..", "bundles", "refseq_viral"]),
    ok = filelib:ensure_dir(Bundles),
    ok = file:write_file(Bundles, Old),

    %% the answers before, from the bundle as built
    Query = filename:join(Tmp, "query.fasta"),
    ok = file:write_file(Query, refs_fasta()),
    Before = gh_tool:gh2k_must(["classify", gh_refs:file(Old, "refs.sketch", node()), Query, "3"]),
    ?assertMatch({_, _}, binary:match(Before, <<"\"ref\":\"NC_000001.1\"">>)),

    {ok, #{refseq_viral := New, refs_sketch := NewSketch, previous := Prev}} = gh_refdb:remap_references(),
    ?assertEqual(Old, Prev),
    ?assertNotEqual(Old, New),

    %% the bundle holds the same files, and only the sketch changed
    M0 = gh_refs:manifest(Old, node()),
    M1 = gh_refs:manifest(New, node()),
    ?assertEqual(lists:sort(maps:keys(M0)), lists:sort(maps:keys(M1))),
    ?assertEqual(maps:remove("refs.sketch", M0), maps:remove("refs.sketch", M1)),
    ?assertEqual(NewSketch, maps:get("refs.sketch", M1)),
    ?assertNotEqual(maps:get("refs.sketch", M0), NewSketch),

    %% it is the mapped format, and every answer is what it was
    Path = gh_refs:file(New, "refs.sketch", node()),
    ?assertEqual(<<"GH2SKT02">>, binary:part(gh_store:read(NewSketch), 0, 8)),
    ?assertEqual(Before, gh_tool:gh2k_must(["classify", Path, Query, "3"])),

    %% the site's bundle is the new one, with the one before kept beside it
    ?assertEqual(New, string:trim(element(2, file:read_file(Bundles)))),
    ?assertEqual(Old, string:trim(element(2, file:read_file(Bundles ++ ".previous")))),

    %% and remapping a bundle that is mapped already does nothing
    ?assertEqual({error, already_mapped}, gh_refdb:remap_references()).

%% The same sketches and index written in GH2SKT01, the format before the mapped one: a fixed-width section per
%% value becomes a length and then the values, reference by reference, and the index becomes (hash, reference) pairs.
%% Only this test needs it; gh2k itself only reads that format.
as_gh2skt01(Bin) ->
    <<"GH2SKT02", K:64/little, S:64/little, N:64/little, M:64/little, ORefLen:64/little, OHashOff:64/little,
      OHashes:64/little, OIdOff:64/little, OIds:64/little, OIdxH:64/little, OIdxR:64/little, _/binary>> = Bin,
    Lens = u64s(Bin, ORefLen, N),
    HashOff = u64s(Bin, OHashOff, N + 1),
    IdOff = u64s(Bin, OIdOff, N + 1),
    Refs =
        [begin
             A = lists:nth(R + 1, HashOff), B = lists:nth(R + 2, HashOff),
             C = lists:nth(R + 1, IdOff), D = lists:nth(R + 2, IdOff),
             Id = binary:part(Bin, OIds + C, D - C),
             Hs = u64s(Bin, OHashes + A * 8, B - A),
             [<<(byte_size(Id)):64/little>>, Id, <<(lists:nth(R + 1, Lens)):64/little>>,
              <<(B - A):64/little>>, [<<H:64/little>> || H <- Hs]]
         end || R <- lists:seq(0, N - 1)],
    Index = [[<<H:64/little>>, <<Rf:32/little>>]
             || {H, Rf} <- lists:zip(u64s(Bin, OIdxH, M), u32s(Bin, OIdxR, M))],
    iolist_to_binary([<<"GH2SKT01", K:64/little, S:64/little, N:64/little, M:64/little>>, Refs, Index]).

u64s(Bin, Off, N) -> [V || <<V:64/little>> <= binary:part(Bin, Off, N * 8)].

u32s(Bin, Off, N) -> [V || <<V:32/little>> <= binary:part(Bin, Off, N * 4)].
