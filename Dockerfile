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

# Online demo (InterSystems Developer Cloud runs this one image on port 52773): the IRIS
# web server serves only /mondaymorning/, and DEMO_MODE=1 replaces the default passwords. See demo/.
USER root
RUN cp /home/irisowner/mondaymorning/demo/httpd-local.conf /usr/irissys/httpd/conf/httpd-local.conf \
 && chown irisowner:irisowner /usr/irissys/httpd/conf/httpd-local.conf \
 && chmod +x /home/irisowner/mondaymorning/demo/start.sh /home/irisowner/mondaymorning/demo/after-start.sh
USER irisowner
ENTRYPOINT ["/tini", "--", "/home/irisowner/mondaymorning/demo/start.sh"]
