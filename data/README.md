# SOA data and release checks

The 2026-12-12 archive contains 3,057 files and 4,625 blocks. Each default type and component key stays stable through version 4. Use a new typed interpretation for a later review that changes the kind. Keep the existing spelling and behavior for previously supported typed loads.

## Reading the registry

The three tab-separated files are the source of truth. Each row in `components.tsv` identifies an SOA file and a component key, its normalized meaning and its file SHA-256. The evidence column names the content-code rule. The exposure column is separate because a standalone mortality assumption does not establish how competing risks were measured in the study. `blocks.tsv` assigns every block exactly once in file order. Multiply by the sign, divide by the indicated divisor and add the second-axis offset before combining blocks. A one-dimensional block explicitly designated select covers duration 1. `coverage.tsv` lists logical axes in storage order. Bounds use `label:lo:hi` with an exclusive upper limit and `*` for an open end. A dash means no exceptions. Unlisted exact labels represent themselves. Unknown coverage cannot support policy lookup. A scale marked `repeat_last_year` in `components.tsv` must also have an open bound on its last calendar year in `coverage.tsv`, which is the rule that `improve` and `cohort` follow. Loading the package stops if the two disagree.

Of 4,078 components, 1,761 represent annual standalone mortality, 1,131 other decrement probabilities, 61 improvement scales and 1,125 other data. Of the last group, 1,012 have unresolved measure. These counts describe rule-based classifications. No count of personal approvals is implied.

- LC accepts 1,761 mortality components and 934 absolute lapse components as candidate assumptions. The latter use full-year lapse exposure with partial exposure for other exits across 457 files. A further 163 lapse components require a declared basis. Horizon, missingness, age basis, open bands and the study population still matter. This counts eligible interpretations before choosing a policy.
- Combined termination includes the 2003 pension turnover and Sarason tables. They already include deaths. Tables 2361–2363, 855 and 860–862 remain data until the layout or competing exit basis is settled.
- 2, 4 and 7 preserve an invalid last rate. A checked path through it throws. Table 2013 retains the published zero tail. A bound life holds its own copy and does not repair suspect rates.
- 1447–1458 use zero-based duration labels in the source. The typed select region starts at one. The reader retains raw labels and all blanks, including unused cells past the age limit in 1118. The 2016 Group Term Life blocks marked per thousand have divisor 1,000. Amounts retain their published unit.

- In 1440–1443 a negative source change denotes a decrease. Typed improvements reverse that sign. In 2953 year 1 ends in 2004. MP and CPM-B scales repeat their final columns under the source rule. AVÖ 2963–2964 contain trend parameters and remain data.
- The central issue-age labels in 352, 354 and 355 differ from 353, which uses lower bounds. On 2361–2363 the first axis of the select region is attained age. The issue age is attained age minus duration plus one. These tables remain unresolved.
- Keys for 408 two-component persistency studies follow the study descriptions. The second description on 1505, 2180, 2240 and 2265 mentions both measures. Their face-amount key follows the study convention. Ambiguous pairs keep numbered keys. RP-2014 employee and healthy annuitant components use a 2014 period origin.
- 987 and 991 hold the RP-2000 combined healthy rates for 2000 (Tables 4-5 and 4-6), like 1594–1599. The SOA describes 987 as base year 1992 and gives no year for 991. The rates for 1992 are in 985, 986, 988–990 and 992.

## Interpreting the ledger

`migration.tsv` lists every ID. It compares the v3 reader on the 2020 and 2026 snapshots with v4 on 2026, using Julia 1.13.4. In the first two columns of results, a successful read means only that the old loader constructed a mortality object. Each component's full interpretation and exceptions are in `components.tsv`. The 1,729 legacy mortality candidates are the v3 successes with content codes 1, 2, 4, 57, 78, 83, 84 or 85. Of these, 1,696 retain mortality, 32 have a data disposition and one is remarriage. Another 21 newly readable files return mortality directly.

The comparison uses each version's first ultimate age and default uniform deaths. Columns `from_age` and `endpoint` give the v4 ultimate support. A dash indicates no corresponding calculation. Old results on misclassified data are historical diagnostics only. The refreshed files with changed cells or labels are 2, 4, 7, 2843 and 3601–3604. The [migration guide](../docs/src/migration.md) describes the changes.

Among 1,717 direct mortality results, 956 paths reach extinction, 758 require a temporary horizon or continuation and three encounter invalid final rates. The latter two groups show `DomainError` in the full expectation columns. These figures exclude components inside sets. No terminal one is appended. The published rate at the last age covers one more year.

## Refreshing the snapshot

1. Compare the archive digest, file list and per-file hashes with the registry. Recheck changed sources, descriptions, contradictory metadata, scales, axis bounds, exposure conventions and blank cells before updating rows. Review changed keys for compatibility.
2. Point `Artifacts.toml` at the new archive. Run the full tests. The catalogue test reads all files and compares each source cell with its stored destination after scaling and reindexing. Only blank padding past the supported terminal age can be absent from an assembled row.
3. Repeat the comparison by ID. Record changed assumptions, errors and values in the ledger. Retain a regression fixture for each changed rule. Review classification evidence and outstanding unresolved measures before publishing.
