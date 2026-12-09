CREATE USER 'replicador'@'192.168.0.22' IDENTIFIED BY '(aqui va la contraseña que asignamos nosotros)';
GRANT REPLICATION SLAVE ON *.* TO 'replicador'@'192.168.0.22';
FLUSH PRIVILEGES;

CREATE DATABASE laboratorio_replica;
USE laboratorio_replica;

CREATE TABLE alumnos (
    id INT AUTO_INCREMENT PRIMARY KEY,
    nombre VARCHAR(100) NOT NULL,
    grupo VARCHAR(20)
);