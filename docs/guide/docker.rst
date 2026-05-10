Container images
===============================================================================

``hats-import`` is published as an OCI container image so that pipelines can
run on Kubernetes (RSP, EKS, GKE, on-prem) and Singularity/Apptainer hosts
(PSC, university HPC) without managing Python environments by hand.

Registry and tags
-------------------------------------------------------------------------------

Images are published to the GitHub Container Registry under the
``astronomy-commons`` organization:

.. code-block:: console

    ghcr.io/astronomy-commons/hats-import

Two variants are built from the same ``Dockerfile`` for both ``linux/amd64``
and ``linux/arm64``:

* **slim** (default): the base ``hats-import`` install. Smaller image,
  faster pulls. Suitable for most catalog import pipelines.
* **full**: adds ``healpy`` (for HiPSCat conversion) and ``fsspec[full]``
  (for S3, GCS, ABFS, and other remote filesystems).

Tag conventions:

.. list-table::
   :header-rows: 1
   :widths: 35 65

   * - Tag
     - Meaning
   * - ``:latest``
     - Newest released ``slim`` build.
   * - ``:slim``
     - Newest released ``slim`` build (alias for ``:latest``).
   * - ``:full``
     - Newest released ``full`` build.
   * - ``:X.Y.Z``
     - Slim build for release ``X.Y.Z``.
   * - ``:X.Y.Z-full``
     - Full build for release ``X.Y.Z``.
   * - ``:edge`` / ``:edge-full``
     - Latest build from ``main``. Unstable, useful for tracking fixes.
   * - ``:sha-<short>`` / ``:sha-<short>-full``
     - Pinned to a specific commit. Recommended for production.

Each pushed image carries an OCI build provenance attestation and a
software bill of materials (SBOM); both can be inspected with ``cosign``
or ``docker buildx imagetools inspect``.

Quick start (local Docker)
-------------------------------------------------------------------------------

Print the installed version:

.. code-block:: console

    docker run --rm ghcr.io/astronomy-commons/hats-import:latest

Run a Python script that drives an import pipeline. Mount the script and
the input/output directories as volumes:

.. code-block:: console

    docker run --rm \
        -v "$PWD/scripts:/work/scripts:ro" \
        -v "$PWD/data:/work/data" \
        -w /work \
        ghcr.io/astronomy-commons/hats-import:full \
        scripts/import_my_catalog.py

The image's default ``ENTRYPOINT`` is ``python``, so the trailing argument
is interpreted as a script path. Override the entrypoint with
``--entrypoint /bin/bash`` for an interactive shell.

Kubernetes
-------------------------------------------------------------------------------

The image runs as non-root user ``hats`` (uid 1000, gid 1000). A minimal
``Job`` that runs an import script from a ``ConfigMap`` looks like this:

.. code-block:: yaml

    apiVersion: batch/v1
    kind: Job
    metadata:
      name: hats-import-example
    spec:
      backoffLimit: 0
      template:
        spec:
          restartPolicy: Never
          securityContext:
            runAsNonRoot: true
            runAsUser: 1000
            runAsGroup: 1000
            fsGroup: 1000
            seccompProfile:
              type: RuntimeDefault
          containers:
            - name: import
              image: ghcr.io/astronomy-commons/hats-import:full
              args: ["/scripts/import_my_catalog.py"]
              securityContext:
                allowPrivilegeEscalation: false
                readOnlyRootFilesystem: true
                capabilities:
                  drop: ["ALL"]
              resources:
                requests:
                  cpu: "2"
                  memory: 8Gi
                limits:
                  cpu: "4"
                  memory: 16Gi
              volumeMounts:
                - name: scripts
                  mountPath: /scripts
                  readOnly: true
                - name: data
                  mountPath: /data
                - name: tmp
                  mountPath: /tmp
          volumes:
            - name: scripts
              configMap:
                name: hats-import-scripts
            - name: data
              persistentVolumeClaim:
                claimName: catalog-pvc
            - name: tmp
              emptyDir: {}

For larger catalog imports that should distribute across a Dask cluster,
use the `Dask Operator
<https://kubernetes.dask.org/en/latest/operator.html>`__ and reference
the same image for both the scheduler and workers (the ``full`` variant
is recommended so workers have ``healpy`` available).

Singularity / Apptainer
-------------------------------------------------------------------------------

On HPC clusters that run Singularity or Apptainer, pull the OCI image
directly:

.. code-block:: console

    singularity pull hats-import.sif \
        docker://ghcr.io/astronomy-commons/hats-import:full
    singularity exec hats-import.sif python /path/to/import_script.py

Building locally
-------------------------------------------------------------------------------

The ``Dockerfile`` lives at the repo root. Build either variant with:

.. code-block:: console

    docker build --target slim -t hats-import:slim .
    docker build --target full -t hats-import:full .

For a multi-arch build (requires ``docker buildx``):

.. code-block:: console

    docker buildx build \
        --target slim \
        --platform linux/amd64,linux/arm64 \
        -t hats-import:slim \
        --load .

The build accepts a ``VERSION`` build-arg that overrides ``setuptools_scm``,
which is useful when building outside a git checkout:

.. code-block:: console

    docker build --target slim --build-arg VERSION=1.2.3 -t hats-import:1.2.3 .
