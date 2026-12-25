# Docker basics in pictures

The five concepts from Part C of [DAY1.md](DAY1.md): image vs container, layers, volumes, networks and ports.

> The PC port here is **5433**, not 5432, because PostgreSQL 18 on Windows already uses 5432.

## 1. The big picture

What your PC looks like after Part C, step 2, with the second container from step 4 running.

```text
+------------------------------------------------------+
| WINDOWS 11                                           |
|   Windows Postgres 18 uses port 5432                 |
|   Your app connects to localhost:5433                |
|              |                                       |
|              v                                       |
|         [ PC port 5433 ]                             | <-- (5) PORT: door from your
|              |                                       |     PC into the container
|  +-----------|------------------------------------+  |
|  | WSL2 + DOCKER (Linux)                          |  |
|  |           |                                    |  |
|  |  === MEMORY (RAM, 10 GB limit) =============   |  |
|  |           |                                    |  |
|  |  +--------|---------------------------------+  |  |
|  |  | qo-net |                                 |  |  | <-- (4) NETWORK: containers
|  |  |        v                                 |  |  |     find each other by name
|  |  |  +-------------+      +---------------+  |  |  |
|  |  |  | qo-pg       |<-----| 2nd container |  |  |  | <-- (1) CONTAINER: a running
|  |  |  | port 5432   |      | psql -h qo-pg |  |  |  |     program made from an image
|  |  |  +-------------+      +---------------+  |  |  |
|  |  |     ^       |                            |  |  |
|  |  +-----|-------|----------------------------+  |  |
|  |        |       |                               |  |
|  |     created   saves                            |  |
|  |      from     data                             |  |
|  |        |       |                               |  |
|  |  === DISK (E: drive) =======================   |  |
|  |        |       |                               |  |
|  |        |       v                               |  |
|  |        |    +---------------------+            |  |
|  |        |    | VOLUME qo-pgdata    |            |  | <-- (3) VOLUME: data stays when
|  |        |    | table: notes        |            |  |     the container is deleted
|  |        |    +---------------------+            |  |
|  |        |                                       |  |
|  |  +---------------------+                       |  |
|  |  | IMAGE postgres:17   |                       |  | <-- (1) IMAGE: read-only
|  |  |  [ layer: settings ]|                       |  |     template on disk
|  |  |  [ layer: Postgres ]|                       |  | <-- (2) LAYERS: stacked pieces
|  |  |  [ layer: Linux    ]|                       |  |     that make up the image
|  |  +---------------------+                       |  |
|  +------------------------------------------------+  |
+------------------------------------------------------+
```

The layers are simplified. The real image has more than three.

## 2. Each concept up close

### (1) Image vs container

An image is the recipe. A container is the dish made from it.

```text
                              +--> [ container qo-pg  ]  running
[ IMAGE postgres:17 ] --------+
   read-only, on disk         +--> [ container qo-tmp ]  running
```

### (2) Layers

Every container shares the image's read-only layers and adds one small writable layer of its own.

```text
+---------------------------+
| writable layer            | <-- belongs to one container, deleted with it
+===========================+
| layer: settings           | <-+
+---------------------------+   |
| layer: Postgres           | <-+-- the image: read-only, shared, reused
+---------------------------+   |
| layer: Linux files        | <-+
+---------------------------+
```

### (3) Volumes

The container is disposable. The volume is not.

```text
 step 2-3: write data      step 5: delete it        step 5: run it again

 +-------------+                                    +-------------+
 |    qo-pg    |              (deleted)             |  new qo-pg  |
 +-------------+                                    +-------------+
        |                                                  |
        v                                                  v
 +-------------+           +-------------+          +-------------+
 |  qo-pgdata  |           |  qo-pgdata  |          |  qo-pgdata  |
 |  'survived' |           |  'survived' |          |  'survived' |
 +-------------+           +-------------+          +-------------+
```

### (4) Networks

Containers on the same network use names, not IP addresses.

```text
+-- qo-net ------------------------------------------+
|                                                    |
|  [ 2nd container ] --- qo-pg:5432 --> [ qo-pg ]   |
|                                                    |
+----------------------------------------------------+
        no PC port needed: the traffic stays inside Docker
```

### (5) Ports

`-p 5433:5432` means `PC port : container port`.

```text
localhost:5432 ------------------------> Windows Postgres 18
localhost:5433 ---> [ -p 5433:5432 ] --> qo-pg, port 5432 (Postgres 17)
```

## 3. The command, matched to the concepts

```bash
docker run -d --name qo-pg --network qo-net \
  -e POSTGRES_PASSWORD=devonly \
  -v qo-pgdata:/var/lib/postgresql/data \
  -p 5433:5432 postgres:17
```

```text
--name qo-pg      --> (1) container name
--network qo-net  --> (4) network to join
-e POSTGRES_...   -->     a setting: the database password
-v qo-pgdata:...  --> (3) volume : folder inside the container
-p 5433:5432      --> (5) PC port : container port
postgres:17       --> (1) image to run, made of (2) layers
```

## 4. What survives `docker rm -f qo-pg`?

| Thing | Where it lives | After deletion |
|---|---|---|
| Running program | RAM | Gone |
| Container's writable layer | Disk | Gone |
| Image and its layers | Disk | Stays |
| Volume `qo-pgdata` | Disk | **Stays** |
| Network `qo-net` | Rules managed by Docker and Linux | Stays |
| PC port 5433 | Rules managed by Docker and Linux | Freed |

**Remember:** containers are disposable, volumes are not.
