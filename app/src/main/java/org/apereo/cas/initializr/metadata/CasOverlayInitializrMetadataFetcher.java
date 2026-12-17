package org.apereo.cas.initializr.metadata;

import org.apereo.cas.initializr.config.CasInitializrProperties;
import org.apereo.cas.initializr.config.SupportedVersion;
import org.apereo.cas.initializr.web.VersionUtils;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.cache.annotation.Cacheable;
import org.springframework.data.mongodb.core.MongoTemplate;
import org.springframework.util.StringUtils;

import java.util.Comparator;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Set;

@RequiredArgsConstructor
@Slf4j
public class CasOverlayInitializrMetadataFetcher implements InitializrMetadataFetcher {
    private final MongoTemplate mongoTemplate;
    private final CasInitializrProperties properties;

    @Cacheable(value = "cas.modules", key = "#casVersion")
    @Override
    public List<CasDependency> fetch(final String casVersion) {
        for (var collection : getModuleCollections(casVersion)) {
            log.debug("Fetching CAS modules from collection {} for {}", collection, casVersion);
            var dependencies = mongoTemplate.findAll(CasDependency.class, collection);
            if (!dependencies.isEmpty()) {
                dependencies.sort(Comparator.comparing(o -> o.getDetails().getCategory()));
                return dependencies;
            }
        }
        log.warn("No CAS modules found for {}", casVersion);
        return List.of();
    }

    private Set<String> getModuleCollections(final String casVersion) {
        var version = VersionUtils.parse(casVersion);
        var collections = new LinkedHashSet<String>();
        collections.add(getCollectionName(casVersion));
        for (var offset = 1; offset <= 2 && offset <= version.getPatch(); offset++) {
            collections.add("casmodules" + version.getMajor() + version.getMinor() + (version.getPatch() - offset));
        }
        properties.getSupportedVersions().stream()
            .filter(supported -> casVersion.equals(supported.getVersion()))
            .findFirst()
            .map(SupportedVersion::getPlatformVersion)
            .filter(StringUtils::hasText)
            .map(this::getCollectionName)
            .ifPresent(collections::add);
        return collections;
    }

    private String getCollectionName(final String casVersion) {
        return "casmodules" + casVersion.replace("-SNAPSHOT", "")
            .replace(".", "")
            .replaceFirst("-RC\\d*", "")
            .replaceFirst("-M\\d*", "");
    }
}
