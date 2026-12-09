SELECT * FROM laboratorio_replica.alumnos;

DELETE FROM laboratorio_replica.alumnos WHERE id = 2;

UPDATE laboratorio_replica.alumnos SET grupo = 'B' WHERE id = 3;

SELECT * FROM laboratorio_replica.alumnos;