# syntax=docker/dockerfile:1
# Official ERPNext image plus the apps in apps/. Nothing is patched in ERPNext.
#
# To upgrade ERPNext, change the tag AND the digest below. CI reads the
# version from this line to name the image (v16.64.0-<commit>).
FROM frappe/erpnext:v16.64.0@sha256:12344f66d69c50183c6873a2cd0a20f0377b9e3945fde724e958a3ee43cb0fde

COPY --chown=frappe:0 apps/ /home/frappe/frappe-bench/apps/

# No dependencies to download: the build backend (flit) is installed first,
# in the same layer, and removed again.
RUN uv pip install --python env/bin/python flit_core==3.12.0 \
  && uv pip install --python env/bin/python --no-deps --no-build-isolation \
       --editable apps/erpnext_tunisia \
  && uv pip uninstall --python env/bin/python flit_core \
  && env/bin/python -c "import erpnext_tunisia.hooks"

# Read by the migrate Job to know if this image was already deployed on a site.
ARG IMAGE_VERSION=local
ENV IMAGE_VERSION=${IMAGE_VERSION}
