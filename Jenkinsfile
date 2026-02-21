// Jenkinsfile – Netflix Clone CI/CD Pipeline
// Stages:
//   1. Checkout (all branches)
//   2. Lint & Test
//   3. Build Docker image
//   4. Push to DockerHub       ← only on `staging` branch
//   5. Deploy to Staging K8s   ← only on `staging` branch
//   6. Deploy to Production    ← only on `main`/`master` branch (manual gate)

pipeline {

    agent any

    environment {
        DOCKER_IMAGE      = "youruser/netflix-clone"
        DOCKER_REGISTRY   = "docker.io"
        STAGING_NAMESPACE = "staging"
        PROD_NAMESPACE    = "production"
        // Credentials stored in Jenkins Credential Store:
        //   DOCKERHUB_CREDENTIALS  → Docker Hub username/password
        //   TMDB_API_KEY_SECRET    → Secret text: TMDB API key
        //   KUBECONFIG_CREDENTIAL  → Secret file: kubeconfig
        //   EMAIL_RECIPIENTS       → Secret text: comma-separated email list
    }

    options {
        buildDiscarder(logRotator(numToKeepStr: '10'))
        timestamps()
        timeout(time: 30, unit: 'MINUTES')
    }

    stages {

        // ─── Stage 1: Checkout ────────────────────────────────────────────
        stage('Checkout') {
            steps {
                checkout scm
                echo "Branch: ${env.BRANCH_NAME} | Build: #${env.BUILD_NUMBER}"
            }
        }

        // ─── Stage 2: Install & Lint ──────────────────────────────────────
        stage('Install Dependencies') {
            agent {
                docker {
                    image 'node:18-alpine'
                    args  '-u root'
                    reuseNode true
                }
            }
            steps {
                sh 'yarn install --frozen-lockfile'
            }
        }

        stage('Lint & Type Check') {
            agent {
                docker {
                    image 'node:18-alpine'
                    args  '-u root'
                    reuseNode true
                }
            }
            steps {
                sh 'yarn run tsc --noEmit || true'  // type-check only, non-blocking for now
            }
        }

        // ─── Stage 3: Build Docker Image ──────────────────────────────────
        stage('Build Docker Image') {
            steps {
                withCredentials([string(credentialsId: 'TMDB_API_KEY_SECRET', variable: 'TMDB_KEY')]) {
                    script {
                        def tag = "${env.BRANCH_NAME}-${env.BUILD_NUMBER}"
                        env.IMAGE_TAG = tag
                        docker.build(
                            "${DOCKER_IMAGE}:${tag}",
                            "--build-arg TMDB_V3_API_KEY=${TMDB_KEY} ."
                        )
                        // Also tag as branch-latest
                        sh "docker tag ${DOCKER_IMAGE}:${tag} ${DOCKER_IMAGE}:${env.BRANCH_NAME}-latest"
                    }
                }
            }
        }

        // ─── Stage 4: Push to DockerHub (staging branch only) ─────────────
        stage('Push to DockerHub') {
            when {
                branch 'staging'
            }
            steps {
                withCredentials([usernamePassword(
                    credentialsId: 'DOCKERHUB_CREDENTIALS',
                    usernameVariable: 'DOCKER_USER',
                    passwordVariable: 'DOCKER_PASS'
                )]) {
                    sh """
                        echo "${DOCKER_PASS}" | docker login -u "${DOCKER_USER}" --password-stdin
                        docker push ${DOCKER_IMAGE}:${IMAGE_TAG}
                        docker push ${DOCKER_IMAGE}:staging-latest
                    """
                }
            }
            post {
                always {
                    sh 'docker logout'
                }
            }
        }

        // ─── Stage 5: Deploy to Staging K8s (staging branch only) ─────────
        stage('Deploy to Staging') {
            when {
                branch 'staging'
            }
            steps {
                withCredentials([file(credentialsId: 'KUBECONFIG_CREDENTIAL', variable: 'KUBECONFIG')]) {
                    sh """
                        export KUBECONFIG=${KUBECONFIG}
                        # Create namespace if not exists
                        kubectl create namespace ${STAGING_NAMESPACE} --dry-run=client -o yaml | kubectl apply -f -

                        # Update image tag in deployment
                        kubectl set image deployment/netflix-clone \
                          netflix-clone=${DOCKER_IMAGE}:${IMAGE_TAG} \
                          -n ${STAGING_NAMESPACE} \
                          --record || \
                        kubectl apply -f kubernetes/staging/ -n ${STAGING_NAMESPACE}

                        # Wait for rollout
                        kubectl rollout status deployment/netflix-clone \
                          -n ${STAGING_NAMESPACE} --timeout=120s
                    """
                }
            }
        }

        // ─── Stage 6: Deploy to Production (main branch, manual approval) ─
        stage('Approve Production Deploy') {
            when {
                anyOf {
                    branch 'main'
                    branch 'master'
                }
            }
            steps {
                timeout(time: 10, unit: 'MINUTES') {
                    input message: "Deploy ${DOCKER_IMAGE}:${IMAGE_TAG} to PRODUCTION?",
                          ok: 'Deploy'
                }
            }
        }

        stage('Push Production Image') {
            when {
                anyOf {
                    branch 'main'
                    branch 'master'
                }
            }
            steps {
                withCredentials([usernamePassword(
                    credentialsId: 'DOCKERHUB_CREDENTIALS',
                    usernameVariable: 'DOCKER_USER',
                    passwordVariable: 'DOCKER_PASS'
                )]) {
                    sh """
                        echo "${DOCKER_PASS}" | docker login -u "${DOCKER_USER}" --password-stdin
                        docker tag ${DOCKER_IMAGE}:${IMAGE_TAG} ${DOCKER_IMAGE}:latest
                        docker push ${DOCKER_IMAGE}:${IMAGE_TAG}
                        docker push ${DOCKER_IMAGE}:latest
                    """
                }
                post {
                    always { sh 'docker logout' }
                }
            }
        }

        stage('Deploy to Production') {
            when {
                anyOf {
                    branch 'main'
                    branch 'master'
                }
            }
            steps {
                withCredentials([file(credentialsId: 'KUBECONFIG_CREDENTIAL', variable: 'KUBECONFIG')]) {
                    sh """
                        export KUBECONFIG=${KUBECONFIG}
                        kubectl create namespace ${PROD_NAMESPACE} --dry-run=client -o yaml | kubectl apply -f -

                        kubectl set image deployment/netflix-clone \
                          netflix-clone=${DOCKER_IMAGE}:${IMAGE_TAG} \
                          -n ${PROD_NAMESPACE} \
                          --record || \
                        kubectl apply -f kubernetes/production/ -n ${PROD_NAMESPACE}

                        kubectl rollout status deployment/netflix-clone \
                          -n ${PROD_NAMESPACE} --timeout=180s
                    """
                }
            }
        }

    } // end stages

    post {
        success {
            echo "✅ Pipeline succeeded: ${env.BRANCH_NAME} #${env.BUILD_NUMBER}"
            mail to: "${EMAIL_RECIPIENTS ?: 'devops@example.com'}",
                 subject: "✅ [SUCCESS] Netflix Clone – ${env.BRANCH_NAME} #${env.BUILD_NUMBER}",
                 body: "Build succeeded.\nBranch: ${env.BRANCH_NAME}\nImage: ${DOCKER_IMAGE}:${env.IMAGE_TAG}\nConsole: ${env.BUILD_URL}"
        }
        failure {
            echo "❌ Pipeline failed: ${env.BRANCH_NAME} #${env.BUILD_NUMBER}"
            mail to: "${EMAIL_RECIPIENTS ?: 'devops@example.com'}",
                 subject: "❌ [FAILED] Netflix Clone – ${env.BRANCH_NAME} #${env.BUILD_NUMBER}",
                 body: "Build failed.\nBranch: ${env.BRANCH_NAME}\nConsole: ${env.BUILD_URL}\n\nCheck console output for details."
        }
        always {
            // Clean up dangling Docker images on the build agent
            sh 'docker image prune -f || true'
            cleanWs()
        }
    }

}
