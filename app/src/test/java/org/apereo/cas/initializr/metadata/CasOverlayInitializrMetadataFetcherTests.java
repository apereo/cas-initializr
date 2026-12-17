package org.apereo.cas.initializr.metadata;

import org.apereo.cas.initializr.config.CasInitializrProperties;
import org.apereo.cas.initializr.config.SupportedVersion;
import org.junit.jupiter.api.Test;
import org.springframework.data.mongodb.core.MongoTemplate;

import java.util.ArrayList;
import java.util.List;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.Mockito.inOrder;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoMoreInteractions;
import static org.mockito.Mockito.when;

class CasOverlayInitializrMetadataFetcherTests {
    private final MongoTemplate mongoTemplate = mock(MongoTemplate.class);

    @Test
    void fallsBackToPlatformAfterTwoMissingPatches() {
        var fetcher = createFetcher("8.0.5", "8.0.0");
        var ldap = new CasDependency();
        ldap.setName("cas-server-support-ldap");
        ldap.getDetails().setCategory("Authentication");
        var saml = new CasDependency();
        saml.setName("cas-server-support-saml");
        saml.getDetails().setCategory("Protocols");
        when(mongoTemplate.findAll(CasDependency.class, "casmodules800")).thenReturn(new ArrayList<>(List.of(saml, ldap)));

        assertEquals(List.of(ldap, saml), fetcher.fetch("8.0.5"));
        var order = inOrder(mongoTemplate);
        for (var collection : List.of("casmodules805", "casmodules804", "casmodules803", "casmodules800")) {
            order.verify(mongoTemplate).findAll(CasDependency.class, collection);
        }
        verifyNoMoreInteractions(mongoTemplate);
    }

    @Test
    void prefersRecentPatchOverPlatform() {
        var fetcher = createFetcher("7.3.9", "7.3.0");
        var modules = new ArrayList<>(List.of(new CasDependency()));
        when(mongoTemplate.findAll(CasDependency.class, "casmodules738")).thenReturn(modules);

        assertEquals(modules, fetcher.fetch("7.3.9"));
        verify(mongoTemplate).findAll(CasDependency.class, "casmodules739");
        verify(mongoTemplate).findAll(CasDependency.class, "casmodules738");
        verifyNoMoreInteractions(mongoTemplate);
    }

    @Test
    void checksReleaseCandidateCollectionOnlyOnce() {
        var fetcher = createFetcher("8.1.0-RC4", "8.1.0-RC4");
        assertTrue(fetcher.fetch("8.1.0-RC4").isEmpty());
        verify(mongoTemplate).findAll(CasDependency.class, "casmodules810");
        verifyNoMoreInteractions(mongoTemplate);
    }

    private CasOverlayInitializrMetadataFetcher createFetcher(final String version, final String platformVersion) {
        var supported = new SupportedVersion();
        supported.setVersion(version);
        supported.setPlatformVersion(platformVersion);
        var properties = new CasInitializrProperties();
        properties.setSupportedVersions(List.of(supported));
        return new CasOverlayInitializrMetadataFetcher(mongoTemplate, properties);
    }
}
