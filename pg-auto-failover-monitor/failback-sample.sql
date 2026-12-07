-- A healthy two-node PostgreSQL group with the preferred node fully caught up.
-- Executed on the monitor's Unix socket in a read-only session.
WITH nodes AS (
    SELECT n.*
    FROM pgautofailover.node AS n
    JOIN pgautofailover.formation AS f USING (formationid)
    WHERE n.formationid = :'formation' AND n.groupid = 0 AND f.kind = 'pgsql'
)
SELECT json_build_object(
    'episode', json_build_array(
        p.nodeid, s.nodeid, p.reportedtli, p.statechangetime, s.statechangetime,
        COALESCE((
            SELECT max(eventid)
            FROM pgautofailover.event
            WHERE formationid = :'formation' AND groupid = 0
        ), 0)
    ),
    'host', s.nodehost,
    'port', s.nodeport
)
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
  AND p.reportedlsn = s.reportedlsn AND s.reportedlsn > '0/0'::pg_lsn;
