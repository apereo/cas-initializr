package org.apereo.cas.overlay.casserver.config;

import org.apereo.cas.initializr.contrib.ChainingSingleResourceProjectContributor;
import org.apereo.cas.initializr.contrib.gradle.OverlayGradleDiffContributor;
import org.apereo.cas.initializr.contrib.gradle.OverlayGradleGetJavaClassContributor;
import org.apereo.cas.initializr.contrib.project.ProjectReadMeContributor;
import org.apereo.cas.initializr.contrib.gradle.OverlayGradleBuildContributor;
import org.apereo.cas.initializr.contrib.gradle.OverlayGradlePropertiesContributor;
import org.apereo.cas.overlay.casserver.buildsystem.CasOverlayBuildSystem;
import org.apereo.cas.overlay.casserver.buildsystem.CasOverlayGradleBuild;
import org.apereo.cas.overlay.casserver.contrib.CasOverlayConfigurationDirectoriesContributor;
import org.apereo.cas.overlay.casserver.contrib.CasOverlayLoggingConfigurationContributor;
import org.apereo.cas.overlay.casserver.contrib.agents.CasOverlayAgentGuidanceContributor;
import org.apereo.cas.overlay.casserver.contrib.helm.CasOverlayHelmContributor;
import org.apereo.cas.overlay.casserver.contrib.puppeteer.CasOverlayPuppeteerContributor;
import org.apereo.cas.overlay.casserver.contrib.terraform.CasOverlayTerraformAwsAppRunnerContributor;
import org.apereo.cas.overlay.casserver.contrib.terraform.CasOverlayTerraformAzureContainerAppsContributor;
import org.apereo.cas.overlay.casserver.contrib.terraform.CasOverlayTerraformGcpCloudRunContributor;
import org.apereo.cas.overlay.casserver.customize.DefaultDependenciesBuildCustomizer;

import io.spring.initializr.generator.buildsystem.BuildItemResolver;
import io.spring.initializr.generator.condition.ConditionalOnBuildSystem;
import io.spring.initializr.generator.project.ProjectGenerationConfiguration;
import io.spring.initializr.generator.project.contributor.ProjectContributor;
import io.spring.initializr.generator.spring.build.BuildCustomizer;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.context.ConfigurableApplicationContext;
import org.springframework.context.annotation.Bean;

@ProjectGenerationConfiguration
@ConditionalOnBuildSystem(CasOverlayBuildSystem.ID)
public class CasOverlayProjectGenerationConfiguration {
    @Autowired
    private ConfigurableApplicationContext applicationContext;

    @Bean
    public CasOverlayTerraformAzureContainerAppsContributor casOverlayTerraformAzureContainerAppsContributor() {
        return new CasOverlayTerraformAzureContainerAppsContributor(applicationContext);
    }

    @Bean
    public CasOverlayTerraformGcpCloudRunContributor  casOverlayTerraformGcpCloudRunContributor() {
        return new CasOverlayTerraformGcpCloudRunContributor(applicationContext);
    }
    
    @Bean
    public CasOverlayTerraformAwsAppRunnerContributor casOverlayTerraformAwsAppRunnerContributor() {
        return new CasOverlayTerraformAwsAppRunnerContributor(applicationContext);
    }

    @Bean
    public CasOverlayPuppeteerContributor casOverlayPuppeteerContributor() {
        return new CasOverlayPuppeteerContributor(applicationContext);
    }

    @Bean
    public CasOverlayAgentGuidanceContributor casOverlayAgentGuidanceContributor() {
        return new CasOverlayAgentGuidanceContributor(applicationContext);
    }

    @Bean
    public CasOverlayHelmContributor casOverlayHelmContributor() {
        return new CasOverlayHelmContributor(applicationContext);
    }

    @Bean
    public ChainingSingleResourceProjectContributor casOverlayGradleConfigurationContributor() {
        var chain = new ChainingSingleResourceProjectContributor();
        chain.addContributor(new OverlayGradleBuildContributor(applicationContext));
        chain.addContributor(new CasOverlayConfigurationDirectoriesContributor());
        chain.addContributor(new CasOverlayLoggingConfigurationContributor());
        chain.addContributor(new OverlayGradleDiffContributor(applicationContext));
        chain.addContributor(new OverlayGradleGetJavaClassContributor(applicationContext));
        return chain;
    }

    @Bean
    public ProjectContributor overlayProjectReadMeContributor() {
        return new ProjectReadMeContributor(applicationContext)
            .setAppendFromResource("classpath:overlay/README.md.mustache");
    }

    @Bean
    public ProjectContributor overlayGradlePropertiesContributor() {
        return new OverlayGradlePropertiesContributor(applicationContext);
    }

    @Bean
    public CasOverlayGradleBuild gradleBuild(final ObjectProvider<BuildCustomizer<CasOverlayGradleBuild>> buildCustomizers,
                                             final ObjectProvider<BuildItemResolver> buildItemResolver) {
        var build = new CasOverlayGradleBuild(buildItemResolver.getIfAvailable());
        var customizers = buildCustomizers.orderedStream().toList();
        customizers.forEach(c -> c.customize(build));
        return build;
    }

    @Bean
    public BuildCustomizer<CasOverlayGradleBuild> defaultDependenciesBuildCustomizer() {
        return new DefaultDependenciesBuildCustomizer(applicationContext);
    }
}
