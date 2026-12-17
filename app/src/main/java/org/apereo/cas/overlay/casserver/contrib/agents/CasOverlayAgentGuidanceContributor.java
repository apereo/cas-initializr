package org.apereo.cas.overlay.casserver.contrib.agents;

import org.apereo.cas.initializr.config.CasInitializrProperties;
import org.apereo.cas.initializr.contrib.TemplatedProjectContributor;
import org.apereo.cas.initializr.web.OverlayProjectDescription;
import org.apereo.cas.initializr.web.VersionUtils;

import lombok.val;
import org.springframework.context.ApplicationContext;

import java.io.IOException;
import java.nio.file.Path;
import java.util.Map;

/**
 * Adds guidance for AI coding agents to generated CAS overlays, unless turned off: an {@code AGENTS.md} with the core rules,
 * a {@code CLAUDE.md} that imports it, and skills under {@code .claude/skills} for settings, service definitions, the user
 * interface and upgrades. The skill for the CAS MCP server is added only when the overlay includes its module. The
 * guidance points to the documentation of the overlay's CAS version and is only generated for CAS 8 and above.
 *
 * @author Misagh Moayyed
 * @since 8.2.0
 */
public class CasOverlayAgentGuidanceContributor extends TemplatedProjectContributor {
    static final String MCP_MODULE = "cas-server-support-mcp";

    static final String MCP_SKILL = "cas-overlay-mcp";

    private static final int MIN_CAS_MAJOR_VERSION = 8;

    public CasOverlayAgentGuidanceContributor(final ApplicationContext applicationContext) {
        super(applicationContext, Map.of(
            "./AGENTS.md", "classpath:overlay/agents/AGENTS.md.mustache",
            "./CLAUDE.md", "classpath:overlay/agents/CLAUDE.md.mustache",
            skill("cas-overlay-settings"), template("cas-overlay-settings"),
            skill("cas-overlay-services"), template("cas-overlay-services"),
            skill("cas-overlay-ui"), template("cas-overlay-ui"),
            skill("cas-overlay-upgrade"), template("cas-overlay-upgrade")));
    }

    /**
     * Writes the guidance when the request asks for it and the CAS version supports it, after resolving the
     * documentation version and whether the overlay includes the MCP server module for the templates.
     *
     * @param projectRoot the root directory of the generated overlay
     * @throws IOException when a file cannot be written
     */
    @Override
    public void contribute(final Path projectRoot) throws IOException {
        val project = getOverlayProjectDescription();
        if (project.isAgentGuidanceSupported()
            && VersionUtils.parse(project.getCasVersion()).getMajor() >= MIN_CAS_MAJOR_VERSION) {
            val mcpServer = handleProjectRequestedDependencies(project)
                .stream()
                .anyMatch(dependency -> MCP_MODULE.equals(dependency.getArtifactId()));
            getVariables().put("docsVersion", resolveDocumentationVersion(project));
            getVariables().put("casMcpServer", mcpServer);
            super.contribute(projectRoot);
            if (mcpServer) {
                processTemplatedFile(projectRoot.resolve(skill(MCP_SKILL)), template(MCP_SKILL));
            }
        }
    }

    private static String skill(final String name) {
        return "./.claude/skills/" + name + "/SKILL.md";
    }

    private static String template(final String name) {
        return "classpath:overlay/agents/skills/" + name + "/SKILL.md.mustache";
    }

    /**
     * Finds the folder of the documentation site for the overlay's CAS version, from the branch of the matching supported
     * version, or from the version itself when no supported version matches.
     *
     * @param project the overlay being generated
     * @return the documentation version, such as {@code 8.0.x} or {@code development}
     */
    private String resolveDocumentationVersion(final OverlayProjectDescription project) {
        val properties = applicationContext.getBean(CasInitializrProperties.class);
        return properties.getSupportedVersions()
            .stream()
            .filter(version -> version.getType().equals(project.getBuildSystem().overlayType())
                               && version.getVersion().equals(project.getCasVersion()))
            .findFirst()
            .map(version -> VersionUtils.getDocumentationVersion(version.getBranch()))
            .orElseGet(() -> VersionUtils.getDocumentationVersion(VersionUtils.getBranchName(project.getCasVersion())));
    }
}
