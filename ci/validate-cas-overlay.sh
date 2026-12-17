#!/bin/bash

source ./ci/functions.sh

FETCH_OVERLAY="false"
PREBUILT_INITIALIZR="false"
BUILD_ONLY="false"
APP_SERVER="tomcat"
JVM_VENDOR=""
DEPLOYMENT_TYPE=""
TERRAFORM=""
AGENT_GUIDANCE=""

while (( "$#" )); do
    case "$1" in
    --build-only)
        BUILD_ONLY="true"
        shift 1
        ;;
    --fetch-only)
        FETCH_OVERLAY="true"
        shift 1
        ;;
    --prebuilt-initializr)
        PREBUILT_INITIALIZR="true"
        shift 1
        ;;
    --cas)
        CAS_VERSION="$2"
        shift 2
        ;;
    --jvm-vendor)
        JVM_VENDOR="$2"
        shift 2
        ;;
    --app-server)
        APP_SERVER="$2"
        shift 2
        ;;
    --apache-tomcat)
        TOMCAT_VERSION="$2"
        shift 2
        ;;
    --deployment-type)
        DEPLOYMENT_TYPE="$2"
        shift 2
        ;;
    --terraform)
        TERRAFORM="true"
        shift 1
        ;;
    --agent-guidance)
        AGENT_GUIDANCE="true"
        shift 1
        ;;
    esac
done

CAS_MAJOR_VERSION=`echo $CAS_VERSION | cut -d. -f1`
CAS_MINOR_VERSION=`echo $CAS_VERSION | cut -d. -f2`
CAS_PATCH_VERSION=`echo $CAS_VERSION | cut -d. -f3`
CAS_SECURITY_VERSION=`echo $CAS_VERSION | cut -d. -f4`

if [[ "${FETCH_OVERLAY}" == "true" && "${PREBUILT_INITIALIZR}" == "false" ]]; then
  printgreen "Building CAS Initializr to fetch overlay ${CAS_VERSION}"
  if ! ./gradlew --configure-on-demand --no-daemon -DskipUI=true \
    clean build -x test -x javadoc -x check --parallel -q; then
    printred "Failed to build CAS Initializr."
    exit 1
  fi
fi

mkdir -p tmp
cd tmp || exit
echo "Working directory: ${PWD}"
if [[ "${FETCH_OVERLAY}" == "true" ]]; then
  parameters="casVersion=${CAS_VERSION}&dependencyCoordinates=cas-server-support-rest"
  if [ ! -z "${APP_SERVER}" ]; then
    printgreen "Requesting application server ${APP_SERVER}"
    parameters="${parameters}&dependencies=webapp-${APP_SERVER}"
  fi
  if [ ! -z "${DEPLOYMENT_TYPE}" ]; then
    printgreen "Requesting deployment type ${DEPLOYMENT_TYPE}"
    parameters="${parameters}&deploymentType=${DEPLOYMENT_TYPE}"
  fi
  if [ ! -z "${TERRAFORM}" ]; then
    printgreen "Requesting Terraform cloud providers"
    parameters="${parameters}&terraformAwsAppRunner=true&terraformAzureContainerApps=true&terraformGcpCloudRun=true"
  fi
  if [ ! -z "${AGENT_GUIDANCE}" ]; then
    printgreen "Requesting AI agent guidance"
    parameters="${parameters}&agentGuidanceSupported=true"
  fi
  
  java -Xdebug -Xrunjdwp:transport=dt_socket,address=5005,server=y,suspend=n -jar ../app/build/libs/app.jar &
  pid=$!
  if ! waitForInitializr "$pid"; then
    kill -9 "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
    exit 1
  fi
  printgreen "Requesting CAS overlay for ${parameters}"
  if ! (set -o pipefail; curl --fail --show-error --connect-timeout 30 --max-time 120 \
    http://localhost:8080/starter.tgz -d "${parameters}" | tar -xzvf -); then
    printred "Failed to fetch CAS overlay ${CAS_VERSION} with parameters ${parameters}"
    kill -9 $pid
    exit 1
  fi
  kill -9 $pid
  if [ ! -z "${AGENT_GUIDANCE}" ]; then
    guidance=(AGENTS.md CLAUDE.md .claude/skills/cas-overlay-settings/SKILL.md .claude/skills/cas-overlay-services/SKILL.md
      .claude/skills/cas-overlay-ui/SKILL.md .claude/skills/cas-overlay-upgrade/SKILL.md)
    if [[ ${CAS_MAJOR_VERSION} -ge 8 ]]; then
      for file in "${guidance[@]}"; do
        if [[ ! -s "${file}" ]]; then
          printred "AI agent guidance file ${file} is missing from the CAS overlay"
          exit 1
        fi
      done
      if [[ -e .claude/skills/cas-overlay-mcp/SKILL.md ]] || grep -q 'cas-overlay-mcp' AGENTS.md; then
        printred "AI agent guidance names the MCP server skill, but the CAS overlay does not include the MCP server module"
        exit 1
      fi
      if grep -rlE '\{\{|\}\}' "${guidance[@]}"; then
        printred "AI agent guidance contains unrendered template tags"
        exit 1
      fi
    elif [[ -e AGENTS.md ]]; then
      printred "AI agent guidance is only generated for CAS 8 and later"
      exit 1
    fi
  fi
  echo -e "CAS overlay is downloaded into directory: " && echo "$PWD"
  [ "$CI" = "true" ] && pkill java
  ls
  printgreen "Downloaded CAS overlay ${CAS_VERSION} successfully."
  exit 0
fi

if [[ "${BUILD_ONLY}" == "true" ]]; then
    printgreen "Chosen JVM vendor: ${JVM_VENDOR}"
    cd $PWD
    printgreen "Building CAS overlay in $PWD"
    ./gradlew clean build -PjvmVendor="${JVM_VENDOR}" --warning-mode all --no-daemon --stacktrace
    if [[ $? -ne 0 ]]; then
      printred "Failed to build CAS overlay ${CAS_VERSION} with JVM vendor ${JVM_VENDOR}"
      exit 1
    fi
    printgreen "Built CAS overlay ${CAS_VERSION} with JVM vendor ${JVM_VENDOR} successfully."
    exit 0
fi

dname="${dname:-CN=cas.example.org,OU=Example,OU=Org,C=US}"
subjectAltName="${subjectAltName:-dns:example.org,dns:localhost,ip:127.0.0.1}"
keystore="/etc/cas/thekeystore"
sudo mkdir -p /etc/cas
printgreen "Generating keystore ${keystore} for CAS with DN=${dname}, SAN=${subjectAltName}"
[ -f "${keystore}" ] && sudo rm "${keystore}"
sudo keytool -genkey -noprompt -alias cas -keyalg RSA -keypass changeit -storepass changeit \
  -keystore "${keystore}" -dname "${dname}" -ext SAN="${subjectAltName}"
if [[ $? -ne 0 ]]; then
  printred "Unable to create CAS keystore ${keystore}"
  exit 1
fi

printgreen "Building CAS overlay in $PWD"
./gradlew clean build --warning-mode all --no-daemon

printgreen "Running CAS overlay with Gradle"
ls -al
./gradlew run -Dspring.profiles.active=none -Dserver.ssl.enabled=false -Dserver.port=8080 &
pid=$!
sleep 80
rc=$(curl -L -k -u casuser:password -o /dev/null --connect-timeout 60 -s  -I -w "%{http_code}" http://localhost:8080/cas/login)
kill -9 $pid
if [ "$rc" == 200 ]; then
    printgreen "Deployed the CAS web application successfully."
else
    printred "Failed to deploy the CAS web application with status $rc."
    exit 1
fi
[ "$CI" = "true" ] && pkill java

if [ "${APP_SERVER}" == "tomcat" ]; then
  printgreen "Downloading Apache Tomcat $TOMCAT_VERSION"
  downloadTomcat "$TOMCAT_VERSION"
  mv build/libs/cas.war ${CATALINA_HOME}/webapps/cas.war

  printgreen "Starting Apache Tomcat $TOMCAT_VERSION to deploy ${CATALINA_HOME}/webapps/cas.war"
  "${CATALINA_HOME}"/bin/startup.sh & >/dev/null 2>&1
  pid=$!
  sleep 30
  rc=$(curl -L -k -u casuser:password -o /dev/null --connect-timeout 60 -s  -I -w "%{http_code}" http://localhost:8080/cas/login)
  "${CATALINA_HOME}"/bin/shutdown.sh & >/dev/null 2>&1
  kill -9 $pid
  if [ "$rc" == 200 ]; then
      printgreen "Deployed the web application successfully."
  else
      printred "Failed to deploy the web application with status $rc."
      exit 1
  fi
  [ "$CI" = "true" ] && pkill java
fi
#ps -ef

if [ "$CAS_MAJOR_VERSION" -lt 8 ]; then
  printgreen "Running CAS Overlay as a standalone executable WAR file"
  ./gradlew clean build -Pexecutable=true --no-daemon
  ./build/libs/cas.war --spring.profiles.active=none --cas.service-registry.core.init-from-json=true \
    --server.ssl.enabled=false --server.port=8090 &
else
   printgreen "Running CAS Overlay as an executable WAR file"
   ./gradlew clean build --no-daemon
   java -jar ./build/libs/cas.war --spring.profiles.active=none \
      --cas.service-registry.core.init-from-json=true \
      --server.ssl.enabled=false --server.port=8090 &
fi

pid=$!
sleep 15
echo "Launched executable CAS with pid ${pid}. Waiting for CAS server to come online..."
until curl -k -L --output /dev/null --silent --fail http://localhost:8090/cas/login; do
   echo -n '.'
   sleep 5
done
echo -e "\n\nReady!"

if [ "$CAS_MAJOR_VERSION" -ge 7 ]; then
    echo "Running duct against CAS Overlay $CAS_VERSION"
    ./gradlew --no-daemon duct -Pduct.service=https://apereo.github.io \
      -Pduct.cas.1=http://localhost:8090/cas -Pduct.debug=true -Pduct.count=1
    [ $? -eq 0 ] && echo "Gradle command ran successfully." || exit 1
fi

echo "Killing process $pid"
kill -9 $pid
[ "$CI" = "true" ] && pkill java
#ps -ef
printgreen "Running Puppeteer test scenarios"
chmod +x ./puppeteer/run.sh
export PUPPETEER_CAS_HOST="http://localhost:8090"
export CAS_ARGS="--spring.profiles.active=none --cas.service-registry.core.init-from-json=true --server.ssl.enabled=false --server.port=8090"

./puppeteer/run.sh
[ $? -eq 0 ] && printgreen "Puppeteer ran successfully." || exit 1
[ "$CI" = "true" ] && pkill java

printgreen "Running CAS Overlay with bootRun"
./gradlew --no-daemon clean build bootRun -Dserver.ssl.enabled=false -Dserver.port=8091 &
pid=$!
sleep 15
printgreen "Launched CAS with pid ${pid} using bootRun. Waiting for CAS server to come online..."
until curl -k -L --output /dev/null --silent --fail http://localhost:8091/cas/login; do
   echo -n '.'
   sleep 5
done
echo -e "\n\nReady!"
echo "Killing process $pid"
kill -9 $pid
[ "$CI" = "true" ] && pkill java
# ps -ef
chmod -R 777 ./*.sh >/dev/null 2>&1

if [[ "$CAS_MAJOR_VERSION" -ge 7 ]]; then
    printgreen "Building Docker image with Spring Boot"
    ./gradlew --no-daemon bootBuildImage
fi

printgreen "Building Docker image with Jib"
publishDockerImage

printgreen "Verify Java Version"
./gradlew --no-daemon verifyRequiredJavaVersion
[ $? -eq 0 ] && echo "Gradle command ran successfully." || exit 1

printgreen "Downloading Shell"
./gradlew --no-daemon downloadShell runShell
[ $? -eq 0 ] && echo "Gradle command ran successfully." || exit 1

printgreen "Listing Views"
./gradlew --no-daemon listTemplateViews
[ $? -eq 0 ] && echo "Gradle command ran successfully." || exit 1

printgreen "Fetching HTML resource"
./gradlew --no-daemon getResource -PresourceName=casGenericSuccessView
[ $? -eq 0 ] && echo "Gradle command ran successfully." || exit 1

printgreen "Fetching message bundle"
./gradlew --no-daemon getResource -PresourceName=messages.properties
[ $? -eq 0 ] && echo "Gradle command ran successfully." || exit 1

printgreen "Creating ZIP archive"
./gradlew --no-daemon zip
[ $? -eq 0 ] && echo "Gradle command ran successfully." || exit 1

printgreen "Configuration Metadata Export"
./gradlew --no-daemon exportConfigMetadata
[ $? -eq 0 ] && echo "Gradle command ran successfully." || exit 1

printgreen "Unzip WAR"
./gradlew --no-daemon unzip
[ $? -eq 0 ] && echo "Gradle command ran successfully." || exit 1

printgreen "Build Container Image w/ Docker"
./gradlew casBuildDockerImage

printgreen "Build Container Image w/ Docker Compose"
docker compose build

printgreen "Create Keystore"
rm -Rf ./certs
./gradlew --no-daemon createKeystore -PcertDir=./certs
[ $? -eq 0 ] && echo "Gradle command ran successfully." || exit 1

if [[ "$CAS_MAJOR_VERSION" -ge 7 ]]; then
  # targetVersion=${CAS_VERSION%-SNAPSHOT}
  targetVersion="${CAS_VERSION}"

  printgreen "OpenRewrite to discover recipes for target version ${targetVersion}..."
  recipes=$(./gradlew --init-script openrewrite.gradle rewriteDiscover -PtargetVersion="${targetVersion}" | grep "org.apereo.cas")
  if [ -z "$recipes" ] ; then
    printred "\nNo OpenRewrite recipes could be found."
    exit 1
  fi
  printgreen "Discovered OpenRewrite recipes: ${recipes}"

  recipeName="org.apereo.cas.cas${CAS_MAJOR_VERSION}${CAS_MINOR_VERSION}${CAS_PATCH_VERSION}${CAS_SECURITY_VERSION}"
  printgreen "OpenRewrite to dry-run recipe ${recipeName}..."
  ./gradlew --init-script openrewrite.gradle rewriteDryRun \
    -PtargetVersion="${targetVersion}" -DactiveRecipe="$recipeName"
  [ $? -eq 0 ] && echo "Gradle command ran successfully." || exit 1

  if [[ "$CAS_MINOR_VERSION" -ge 1 ]]; then
    printgreen "Build CAS web application without executable mode..."
    if ! ./gradlew clean build -Pexecutable=false --no-daemon; then
      printred "Failed to build CAS for the extracted archive launch."
      exit 1
    fi

    printgreen "Extracting Uber WAR from CAS to prepare CDS launch..."
    # Keep extracted files under build so clean removes the previous application server's output.
    # Spring Boot 4.2 defaults to cas.jar when extracting a WAR. Keep the launch filename explicit.
    if ! java -Djarmode=tools -jar build/libs/cas.war extract --destination build/cds --application-filename cas.war; then
      printred "Failed to extract CAS for the CDS launch."
      exit 1
    fi
    if [[ ! -s build/cds/cas.war ]]; then
      printred "Extracted CAS archive build/cds/cas.war is missing or empty."
      exit 1
    fi
    java -jar build/cds/cas.war --spring.profiles.active=none --server.ssl.enabled=false --server.port=8091 &
    pid=$!
    echo "Launched executable CAS with pid ${pid}. Waiting for CAS server to come online..."
    deadline=$((SECONDS + 300))
    while true; do
      if ! kill -0 "$pid" 2>/dev/null; then
        printred "Extracted CAS process ${pid} exited before becoming ready."
        wait "$pid" || true
        exit 1
      fi
      if curl -k -L --output /dev/null --silent --fail --connect-timeout 5 --max-time 5 http://localhost:8091/cas/login; then
        break
      fi
      if (( SECONDS >= deadline )); then
        printred "Extracted CAS did not become ready within 300 seconds."
        kill -9 "$pid"
        exit 1
      fi
      echo -n '.'
      sleep 5
    done
    echo -e "\n\nReady!"
    echo "Killing process $pid"
    kill -9 $pid
    [ "$CI" = "true" ] && pkill java
  fi
fi

[ "$CI" = "true" ] && pkill java
exit 0
