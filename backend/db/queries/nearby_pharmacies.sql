SELECT name,
       ST_Distance(
           location,
           ST_SetSRID(ST_MakePoint(38.7800, 8.9900), 4326)::geography
       ) AS meters
FROM pharmacies
WHERE status = 'approved'
  AND is_open = true
  AND ST_DWithin(
        location,
        ST_SetSRID(ST_MakePoint(38.7800, 8.9900), 4326)::geography,
        3000
      )
ORDER BY meters;