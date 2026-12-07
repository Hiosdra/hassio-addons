-- Recheck the healthy pair and its episode in the promotion statement itself.
WITH nodes AS (
    SELECT n.*
    FROM pgautofailover.node AS n
    JOIN pgautofailover.formation AS f USING (formationid)
    WHERE n.formationid = :'formation' AND n.groupid = 0 AND f.kind = 'pgsql'
), eligible AS (
SELECT jsonb_build_object(
    'episode', jsonb_build_array(
        p.nodeid, s.nodeid, p.reportedtli, p.statechangetime, s.statechangetime,
        COALESCE((
            SELECT max(eventid)
            FROM pgautofailover.event
            WHERE formationid = :'formation' AND groupid = 0
        ), 0)
    ),
    'host', s.nodehost,
    'port', s.nodeport,
    'wal_caught_up', p.reportedlsn = s.reportedlsn
) AS sample
FROM nodes AS p CROSS JOIN nodes AS s
WHERE (SELECT count(*) FROM nodes) = 2
  AND p.nodename = :'peer' AND s.nodename = :'preferred'
  AND p.reportedstate = 'primary' AND p.goalstate = 'primary'
  AND s.reportedstate = 'secondary' AND s.goalstate = 'secondary'
  AND p.reportedpgisrunning AND s.reportedpgisrunning
  AND p.health = 1 AND s.health = 1
  AND least(p.reporttime, s.reporttime, p.healthchecktime, s.healthchecktime)
        >= statement_timestamp() - interval '12 seconds'
  AND greatest(p.reporttime, s.reporttime, p.healthchecktime, s.healthchecktime)
        <= statement_timestamp()
  AND p.replicationquorum AND s.replicationquorum
  AND s.candidatepriority > 0
  AND p.replication_stall_since IS NULL AND s.replication_stall_since IS NULL
  AND p.sysidentifier = s.sysidentifier
  AND p.reportedtli = s.reportedtli
  AND p.reportedlsn > '0/0'::pg_lsn AND s.reportedlsn > '0/0'::pg_lsn
)
SELECT CASE WHEN :'apply' = 'true'
            THEN to_jsonb(pgautofailover.perform_promotion(:'formation', :'preferred'))
            ELSE sample END
FROM eligible
WHERE :'apply' <> 'true' OR (
    sample->'episode' = :'episode'::jsonb
    AND sample->'wal_caught_up' = 'true'::jsonb
);
