# Monday Morning on InterSystems Supply Chain Orchestrator Community Edition
ARG IMAGE=containers.intersystems.com/intersystems/supplychainorchestrator-community:2026.1-1.7.3
FROM $IMAGE

WORKDIR /home/irisowner/mondaymorning
COPY --chown=irisowner:irisowner . .

# Start IRIS once at build time: install IPM, then install this module with IPM
# (loads classes, data, cubes, KPIs, web apps, weather service) and run the unit tests.
RUN iris start IRIS \
 && iris session IRIS < iris.script \
 && iris stop IRIS quietly
