# Qwen4-35B-A3B (EN k160, Q4_K_M) served by the Strata engine, for a RunPod load-balancing endpoint.
# Stage 1 compiles Strata for NVIDIA RTX 40-series / L40S / RTX 6000 Ada (sm_89). The model files are NOT in the image:
# start.sh downloads them from Hugging Face when a worker starts.

FROM nvidia/cuda:12.9.2-devel-ubuntu24.04 AS build
ARG STRATA_SHA=60ae5d102c20aa51bde0eeb77ab4cb21d935973b
ARG JOBS=4
RUN apt-get update && apt-get install -y --no-install-recommends git cmake ninja-build build-essential ca-certificates \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /src
RUN git init strata && cd strata \
    && git remote add origin https://github.com/Niko1221/Strata.git \
    && git fetch --depth 1 origin ${STRATA_SHA} \
    && git checkout FETCH_HEAD
RUN cmake -S strata/engine -B /build -G Ninja -DCMAKE_BUILD_TYPE=Release \
        -DSTRATA_ENABLE_CUDA=ON -DSTRATA_NATIVE_EXPERTS=ON -DSTRATA_BUILD_TESTS=OFF \
        -DCMAKE_CUDA_ARCHITECTURES=89 -DSTRATA_GEOMETRY=q4_lite \
    && cmake --build /build --target strata -j${JOBS}

FROM nvidia/cuda:12.9.2-devel-ubuntu24.04
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends python3 python3-venv aria2 curl ca-certificates \
    && rm -rf /var/lib/apt/lists/*
COPY --from=build /build/strata /opt/strata/bin/strata
COPY --from=build /src/strata/terminal /opt/strata/terminal
COPY --from=build /src/strata/LICENSE /opt/strata/LICENSE-Strata
RUN rm -rf /opt/strata/terminal/tests /opt/strata/terminal/bench \
    && python3 -m venv /opt/venv \
    && /opt/venv/bin/pip install --no-cache-dir -r /opt/strata/terminal/requirements.txt
COPY health.py start.sh /opt/ea/
RUN chmod +x /opt/ea/start.sh
ENV PORT=8080 PORT_HEALTH=8081 WORK_DIR=/work
EXPOSE 8080 8081
CMD ["/opt/ea/start.sh"]
