% This file is part of OpenModelica.
% Copyright (c) 1998-CurrentYear, Open Source Modelica Consortium (OSMC),
% c/o Linköpings universitet, Department of Computer and Information Science,
% SE-58183 Linköping, Sweden.
%
% All rights reserved.
%
% THIS PROGRAM IS PROVIDED UNDER THE TERMS OF THE BSD NEW LICENSE OR THE
% AGPL VERSION 3 LICENSE OR THE OSMC PUBLIC LICENSE (OSMC-PL) VERSION 1.8.
% ANY USE, REPRODUCTION OR DISTRIBUTION OF THIS PROGRAM CONSTITUTES RECIPIENT'S
% ACCEPTANCE OF THE BSD NEW LICENSE OR THE OSMC PUBLIC LICENSE OR THE AGPL
% VERSION 3, ACCORDING TO RECIPIENTS CHOICE.
%
% The OpenModelica software and the OSMC (Open Source Modelica Consortium)
% Public License (OSMC-PL) are obtained from OSMC, either from the above
% address, from the URLs: http://www.openmodelica.org or
% https://github.com/OpenModelica/ or
% http://www.ida.liu.se/projects/OpenModelica, and in the OpenModelica
% distribution. GNU AGPL version 3 is obtained from:
% https://www.gnu.org/licenses/licenses.html#GPL. The BSD NEW License is
% obtained from: http://www.opensource.org/licenses/BSD-3-Clause.
%
% This program is distributed WITHOUT ANY WARRANTY; without even the implied
% warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE, EXCEPT AS
% EXPRESSLY SET FORTH IN THE BY RECIPIENT SELECTED SUBSIDIARY LICENSE
% CONDITIONS OF OSMC-PL.

classdef OMMatlab < handle
    properties (Access = private)
        process
        context
        requester
        portfile
        filename
        modelname
        xmlfile
        resultfile=''
        csvfile=''
        mattempdir=''
        simulationoptions=struct
        quantitieslist
        parameterlist=struct
        continuouslist=struct
        inputlist=struct
        outputlist=struct
        mappednames=struct
        overridevariables=struct
        simoptoverride=struct
        inputflag=false
        linearOptions=struct('startTime','0.0','stopTime','1.0','stepSize','0.002','tolerance','1e-6')
        linearfile
        linearFlag=false
        linearmodelname
        linearinputs
        linearoutputs
        linearstates
        linearStateIndex
        linearInputIndex
        linearOutputIndex
        linearquantitylist
        varFilter 
        %fileid
        omhome=''  % installation directory of the omc of this session
    end
    methods
        function obj = OMMatlab(omcpath, version)
            % obj = OMMatlab()                 the default OpenModelica, see locateOMHome
            % obj = OMMatlab(omcpath)          the omc with the given path
            % obj = OMMatlab('', version)      one of the installed versions, e.g. '1.27.0',
            %                                  or '1.27' for the newest installed 1.27.x
            if ~exist('omcpath', 'var')
                omcpath = '';
            end
            if ~exist('version', 'var')
                version = '';
            end
            omcpath = char(omcpath);
            version = char(version);
            if isempty(omcpath)
                obj.omhome = OMMatlab.locateOMHome(version);
                if ~isempty(obj.omhome)
                    if ispc
                        omcpath = replace(fullfile(obj.omhome,'bin','omc.exe'),'\','/');
                    else
                        omcpath = fullfile(obj.omhome,'bin','omc');
                    end
                end
            else
                obj.omhome = fileparts(fileparts(omcpath));
            end
            %randomstring = char(97 + floor(26 .* rand(10,1)))';
            [~,randomstring]=fileparts(tempname);
            if ispc
                if isempty(omcpath)
                    % no OPENMODELICAHOME and no OPENMODELICAHOME_<version>: use omc from PATH
                    omcpath = 'omc';
                end
                % quoted: the installation directory can contain spaces (C:\Program Files\...)
                cmd = ['START "" /b "',omcpath,'" --interactive=zmq -z=matlab.',randomstring];
                portfile = strcat('openmodelica.port.matlab.',randomstring);
            else
                if ismac && system("which omc") ~= 0
                    %cmd =['/opt/openmodelica/bin/omc --interactive=zmq -z=matlab.',randomstring,' &'];
                    if isempty(omcpath)
                        cmd =['/opt/openmodelica/bin/omc --interactive=zmq -z=matlab.',randomstring, ' >log.txt', ' &'];
                    else
                        cmd =[omcpath, ' --interactive=zmq -z=matlab.',randomstring, ' >log.txt', ' &'];
                    end
                else
                    %cmd =['omc --interactive=zmq -z=matlab.',randomstring,' &'];
                    if isempty(omcpath)
                        cmd =['omc --interactive=zmq -z=matlab.',randomstring, ' >log.txt', ' &'];
                    else
                        cmd =[omcpath, ' --interactive=zmq -z=matlab.',randomstring, ' >log.txt', ' &'];
                    end
                end
                portfile = strcat('openmodelica.',getenv('USER'),'.port.matlab.',randomstring);
            end
            %disp(cmd)
            system(cmd);
            %pause(0.2);
            obj.portfile = replace(fullfile(tempdir,portfile),'\','/');
            while true
                pause(0.01);
                if(isfile(obj.portfile))
                    filedata=fileread(obj.portfile);
                    break;
                end
            end
            import org.zeromq.*
            obj.context=ZMQ.context(1);
            obj.requester =obj.context.socket(ZMQ.REQ);
            %obj.portfile=replace(fullfile(tempdir,portfile),'\','/');
            %obj.fileid=fileread(obj.portfile);
            obj.requester.connect(filedata);
        end


        function reply = sendExpression(obj,expr)
            %%TODO check for omc process is running or not in a generic way
            %if(~obj.process.HasExited)
                obj.requester.send(expr,0);
                data=obj.requester.recvStr(0);
                % Parse java string object and return in appropriate matlab
                % structure if possible, otherwise return as normal strings
                reply=parseExpression(obj,string(data));
            %else
                %disp("Process Exited, No connection with OMC. Create a new instance of OMMatlab session");
                %return
            %end
        end

        function ModelicaSystem(obj,filename,modelname,libraries,commandLineOptions,variableFilter,customBuildDirectory)
            if (nargin < 2)
                error('Not enough arguments, filename and classname is required');
            end

            if ~exist(filename, 'file')
                msg=filename +" does not exist";
                error(msg);
                return;
            end

            % check for commandLineOptions
            if exist('commandLineOptions', 'var') && ~isempty(commandLineOptions)
                exp=join(["setCommandLineOptions(","""",commandLineOptions,"""",")"]);
                cmdExp=obj.sendExpression(exp);
                if(cmdExp == "false")
                    disp(obj.sendExpression("getErrorString()"));
                    return;
                end
            end
            % set default command Line Options for linearization as
            % linearize() will use the simulation executable and runtime
            % flag -l to perform linearization
            obj.sendExpression("setCommandLineOptions(""--linearizationDumpLanguage=matlab"")");
            obj.sendExpression("setCommandLineOptions(""--generateSymbolicLinearization"")")
            filepath = replace(filename,'\','/');
            %disp(filepath);
            loadfilemsg=obj.sendExpression("loadFile( """+ filepath +""")");
            if (loadfilemsg=="false")
                disp(obj.sendExpression("getErrorString()"));
                return;
            end

            % check for libraries
            if exist('libraries', 'var') && ~isempty(libraries)
                %disp("library given");
                if isa(libraries, 'struct')
                    fields=fieldnames(libraries);
                    for i=1:length(fieldnames(libraries))
                        loadLibraryHelper(obj, fields(i), libraries.(fields{i}));
                    end
                elseif isa(libraries, 'string')
                    for n=1:length(libraries)
                        loadLibraryHelper(obj, libraries{n});
                    end
                elseif isa(libraries, 'cell')
                    for n=1:length(libraries)
                        if isa(libraries{n}, 'struct')
                            fields=fieldnames(libraries{n});
                            for i=1:length(fieldnames(libraries{n}))
                                loadLibraryHelper(obj, fields(i), libraries{n}.(fields{i}));
                            end
                        elseif isa(libraries{n}, 'string')
                            loadLibraryHelper(obj, libraries{n});
                        end
                    end
                else
                    fprintf("| info | loadLibrary() failed, Unknown type detected:, The following patterns are supported \n1).""Modelica""\n2).[""Modelica"", ""PowerSystems""]\n3).struct(""Modelica"", ""3.2.3"")\n");
                    return;
                end
            end

            obj.filename = filename;
            obj.modelname = modelname;
            %tmpdirname = char(97 + floor(26 .* rand(15,1)))';
            
            if exist('variableFilter', 'var') && ~isempty(variableFilter)
                obj.varFilter = join(["variableFilter=","""", variableFilter, """"]);
            else
                obj.varFilter = join(["variableFilter=","""",".*",""""]);
            end

            
            if exist('customBuildDirectory', 'var') && ~isempty(customBuildDirectory)
                if ~isfolder(customBuildDirectory)
                    error(customBuildDirectory, " does not exist");
                    return
                end
                obj.mattempdir = replace(char(customBuildDirectory),'\','/');
            else
                obj.mattempdir = replace(tempname,'\','/');
                mkdir(obj.mattempdir);                
            end    
            obj.sendExpression("cd("""+ obj.mattempdir +""")")
            buildModel(obj)
        end

        function loadLibraryHelper(obj, libname, version)
            if(isfile(libname))
                libmsg = obj.sendExpression("loadFile( """+ libname +""")");
                if (libmsg=="false")
                    disp(obj.sendExpression("getErrorString()"));
                    return;
                end
            else
                if exist('version', 'var')
                    libname = strcat("loadModel(", libname, ", ", "{", """", version, """", "}", ")");
                else
                    libname = strcat("loadModel(", libname, ")");
                end
                %disp(libname)
                libmsg = obj.sendExpression(libname);
                if (libmsg=="false")
                    disp(obj.sendExpression("getErrorString()"));
                    return;
                end
            end
        end

        function buildModel(obj)
            buildmodelexpr = join(["buildModel(",obj.modelname,", ", replace(obj.varFilter," ",""),")"]);
            %disp(buildmodelexpr);
            buildModelResult = obj.sendExpression(buildmodelexpr);
            %r2=split(erase(string(buildModelResult),["{","}",""""]),",");
            %disp(r2);
            if(isempty(char(buildModelResult(1))))
                disp(obj.sendExpression("getErrorString()"));
                return;
            end
            %xmlpath =strcat(obj.mattempdir,'\',r2{2});
            xmlpath=fullfile(obj.mattempdir,char(buildModelResult(2)));
            obj.xmlfile = replace(xmlpath,'\','/');
            xmlparse(obj);
        end

        function workdir = getWorkDirectory(obj)
            workdir = obj.mattempdir;
            return;
        end

        function xmlparse(obj)
            if isfile(obj.xmlfile)
                xDoc=xmlread(obj.xmlfile);
                % DefaultExperiment %
                allexperimentitems = xDoc.getElementsByTagName('DefaultExperiment');
                obj.simulationoptions.('startTime') = char(allexperimentitems.item(0).getAttribute('startTime'));
                obj.simulationoptions.('stopTime') = char(allexperimentitems.item(0).getAttribute('stopTime'));
                obj.simulationoptions.('stepSize') = char(allexperimentitems.item(0).getAttribute('stepSize'));
                obj.simulationoptions.('tolerance') = char(allexperimentitems.item(0).getAttribute('tolerance'));
                obj.simulationoptions.('solver') = char(allexperimentitems.item(0).getAttribute('solver'));

                % ScalarVariables %
                allvaritem = xDoc.getElementsByTagName('ScalarVariable');
                for k = 0:allvaritem.getLength-1
                    scalar=struct;
                    scalar.('name')=char(allvaritem.item(k).getAttribute('name'));
                    scalar.('changeable')=char(allvaritem.item(k).getAttribute('isValueChangeable'));
                    scalar.('description')=char(allvaritem.item(k).getAttribute('description'));
                    scalar.('variability')=char(allvaritem.item(k).getAttribute('variability'));
                    scalar.('causality') =char(allvaritem.item(k).getAttribute('causality'));
                    scalar.('alias')=char(allvaritem.item(k).getAttribute('alias'));
                    scalar.('aliasVariable')=char(allvaritem.item(k).getAttribute('aliasVariable'));
                    scalar.('aliasVariableId')=char(allvaritem.item(k).getAttribute('aliasVariableId'));

                    % iterate subchild to find start values of all types
                    childNode = getFirstChild(allvaritem.item(k));
                    while ~isempty(childNode)
                        if childNode.getNodeType == childNode.ELEMENT_NODE
                            if childNode.hasAttribute('start')
                                %disp(name + "=" + char(childNode.getAttribute('start')) + "=" + attr)
                                scalar.('start') = char(childNode.getAttribute('start'));
                            else
                                scalar.('start') = 'None';
                            end
                            if childNode.hasAttribute('min')
                                scalar.('min') = char(childNode.getAttribute('min'));
                            else
                                scalar.('min') = 'None';
                            end
                            if childNode.hasAttribute('max')
                                scalar.('max') = char(childNode.getAttribute('max'));
                            else
                                scalar.('max') = 'None';
                            end
                            %scalar.('value')=value;
                        end
                        childNode = getNextSibling(childNode);
                    end

                    % check for variability parameter and add to parameter list
                    if(obj.linearFlag==false)
                        name=scalar.('name');
                        value=scalar.('start');
                        if(strcmp(scalar.('variability'),'parameter'))
                            try
                                if isfield(obj.overridevariables, name)
                                    obj.parameterlist.(name) = obj.overridevariables.(name);
                                else
                                    obj.parameterlist.(name) = value;
                                end
                            catch ME
                                createvalidnames(obj,name,value,"parameter");
                            end
                        end
                        % check for variability continuous and add to continuous list
                        if(strcmp(scalar.('variability'),'continuous'))
                            try
                                obj.continuouslist.(name) = value;
                            catch ME
                                createvalidnames(obj,name,value,"continuous");
                            end
                        end

                        % check for causality input and add to input list
                        if(strcmp(scalar.('causality'),'input'))
                            try
                                obj.inputlist.(name) = value;
                            catch ME
                                createvalidnames(obj,name,value,"input");
                            end
                        end
                        % check for causality output and add to output list
                        if(strcmp(scalar.('causality'),'output'))
                            try
                                obj.outputlist.(name) = value;
                            catch ME
                                createvalidnames(obj,name,value,"output");
                            end
                        end
                    end
                    if(obj.linearFlag==true)
                        if(scalar.('alias')=="alias")
                            name=scalar.('name');
                            if (name(2) == 'x')
                                obj.linearstates=[obj.linearstates,name(4:end-1)];
                                obj.linearStateIndex=[obj.linearStateIndex, str2double(char(scalar.('aliasVariableId')))];
                            end
                            if (name(2) == 'u')
                                obj.linearinputs=[obj.linearinputs,name(4:end-1)];
                                obj.linearInputIndex=[obj.linearInputIndex, str2double(char(scalar.('aliasVariableId')))];
                            end
                            if (name(2) == 'y')
                                obj.linearoutputs=[obj.linearoutputs,name(4:end-1)];
                                obj.linearOutputIndex=[obj.linearOutputIndex, str2double(char(scalar.('aliasVariableId')))];
                            end
                        end
                        obj.linearquantitylist=[obj.linearquantitylist,scalar];
                    else
                        obj.quantitieslist=[obj.quantitieslist,scalar];
                    end
                end
            else
                msg="xmlfile is not generated";
                error(msg);
                return;
            end
        end

        function result= getQuantities(obj,args)
            if isempty(obj.quantitieslist)
                result = [];
                return;
            end
            if exist('args', 'var')
                tmpresult=[];
                for n=1:length(args)
                    for q=1:length(obj.quantitieslist)
                        if(strcmp(obj.quantitieslist(q).name,args(n)))
                            tmpresult=[tmpresult;obj.quantitieslist(q)];
                        end
                    end
                end
                result=struct2table(tmpresult,'AsArray',true);
            else
                result=struct2table(obj.quantitieslist,'AsArray',true);
            end
            return;
        end

        function result= getLinearQuantities(obj,args)
            if exist('args', 'var')
                tmpresult=[];
                for n=1:length(args)
                    for q=1:length(obj.linearquantitylist)
                        if(strcmp(obj.linearquantitylist(q).name,args(n)))
                            tmpresult=[tmpresult;obj.linearquantitylist(q)];
                        end
                    end
                end
                result=struct2table(tmpresult,'AsArray',true);
            else
                result=struct2table(obj.linearquantitylist,'AsArray',true);
            end
            return;
        end

        function result = getParameters(obj,args)
            if exist('args', 'var')
                param=strings(1,length(args));
                for n=1:length(args)
                    param(n) = obj.parameterlist.(args(n));
                end
                result = param;
            else
                result = obj.parameterlist;
            end
            return;
        end

        function result = getInputs(obj,args)
            if exist('args', 'var')
                inputs=strings(1,length(args));
                for n=1:length(args)
                    inputs(n) = obj.inputlist.(args(n));
                end
                result = inputs;
            else
                result = obj.inputlist;
            end
            return;
        end

        function result = getOutputs(obj,args)
            if exist('args', 'var')
                outputs=strings(1,length(args));
                for n=1:length(args)
                    outputs(n) = obj.outputlist.(args(n));
                end
                result = outputs;
            else
                result = obj.outputlist;
            end
            return;
        end

        function result = getContinuous(obj,args)
            if exist('args', 'var')
                continuous=strings(1,length(args));
                for n=1:length(args)
                    continuous(n) = obj.continuouslist.(args(n));
                end
                result = continuous;
            else
                result = obj.continuouslist;
            end
            return;
        end

        function result = getSimulationOptions(obj,args)
            if exist('args', 'var')
                simoptions=strings(1,length(args));
                for n=1:length(args)
                    simoptions(n) = obj.simulationoptions.(args(n));
                end
                result = simoptions;
            else
                result = obj.simulationoptions;
            end
            return;
        end

        function result = getLinearizationOptions(obj,args)
            if exist('args', 'var')
                linoptions=strings(1,length(args));
                for n=1:length(args)
                    linoptions(n) = obj.linearOptions.(args(n));
                end
                result = linoptions;
            else
                result = obj.linearOptions;
            end
            return;
        end

        % Set Methods
        function setParameters(obj,args)
            if exist('args', 'var')
                for n=1:length(args)
                    val=replace(args(n)," ","");
                    value=split(val,"=");
                    if(isfield(obj.parameterlist,char(value(1))))
                        if isParameterChangeable(obj, value(1), value(2))
                            obj.parameterlist.(value(1))= value(2);
                            obj.overridevariables.(value(1))= value(2);
                        end
                    else
                        disp(value(1) + " is not a parameter");
                        return;
                    end
                end
            end
        end

        % check for parameter modifiable or not
        function result = isParameterChangeable(obj, name, value)
            if (isfield(obj.mappednames, char(name)))
                tmpname = obj.mappednames.(name);
            else
                tmpname = name;
            end
            q = getQuantities(obj, string(tmpname));
            if q.changeable{1} == "false"
                disp("| info |  setParameters() failed : It is not possible to set the following signal " + """" + name + """" + ", It seems to be structural, final, protected or evaluated or has a non-constant binding, use sendExpression(setParameterValue("+ obj.modelname + ", " + name + ", " + value + "), parsed=false)" + " and rebuild the model using buildModel() API")
                result = false;
                return;
            end
            result = true;
            return;
        end

        function setSimulationOptions(obj,args)
            if exist('args', 'var')
                for n=1:length(args)
                    val=replace(args(n)," ","");
                    value=split(val,"=");
                    if(isfield(obj.simulationoptions,char(value(1))))
                        obj.simulationoptions.(value(1))= value(2);
                        obj.simoptoverride.(value(1)) = value(2);
                        %obj.overridevariables.(value(1))= value(2);
                    else
                        disp(value(1) + " is not a Simulation Option");
                        return;
                    end
                end
            end
        end

        function setLinearizationOptions(obj,args)
            if exist('args', 'var')
                for n=1:length(args)
                    val=replace(args(n)," ","");
                    value=split(val,"=");
                    if(isfield(obj.linearOptions,char(value(1))))
                        obj.linearOptions.(value(1))= value(2);
                        obj.linearOptions.(value(1))= value(2);
                    else
                        disp(value(1) + " is not a Linearization Option");
                        return;
                    end
                end
            end
        end

        function setInputs(obj,args)
            if exist('args', 'var')
                for n=1:length(args)
                    val=replace(args(n)," ","");
                    value=split(val,"=");
                    if(isfield(obj.inputlist,char(value(1))))
                        obj.inputlist.(value(1))= value(2);
                        obj.inputflag=true;
                    else
                        disp(value(1) + " is not a Input");
                        return;
                    end
                end
            end
        end

        function createcsvData(obj, startTime, stopTime)
            obj.csvfile = replace(fullfile(obj.mattempdir,[char(obj.modelname),'.csv']),'\','/');
            fileID = fopen(obj.csvfile,"w");
            %disp(strjoin(fieldnames(obj.inputlist),","));
            fields=fieldnames(obj.inputlist);
            % check for mapped names incase of array vars
            fprintf(fileID, "time,");
            for i=1:length(fields)
                if (isfield(obj.mappednames, char(fields(i))))
                    mappedNames = obj.mappednames.(fields{i});
                else
                    mappedNames = char(fields(i));
                end
                fprintf(fileID, [mappedNames, ',']);
            end
            fprintf(fileID, "end\n");
            %csvdata = obj.inputlist;
            %time=strings(1,length(csvdata));
            time=[];
            count=1;
            tmpcsvdata=struct;
            for i=1:length(fieldnames(obj.inputlist))
                %disp(fields(i));
                %disp(obj.inputlist.(fields{i}));
                %disp("loop"+ num2str(i))
                %disp(fields{i})
                var = obj.inputlist.(fields{i});
                if(isempty(var))
                    var="0";
                end
                s1 = eval(replace(replace(replace(replace(var,"[","{"),"]","}"),"(","{"),")","}"));
                tmpcsvdata.(char(fields(i))) = s1;
                %csvdata.()=s1;
                %disp(length(s1));
                if(length(s1)>1)
                    for j=1:length(s1)
                        t = s1(j);
                        %disp(t{1}{1});
                        %time(count)=t{1}{1};
                        time=[time,t{1}{1}];
                        count=count+1;
                    end
                end
            end
            %disp(tmpcsvdata)
            %disp(length(time))
            if(isempty(time))
                time=[str2double(startTime),str2double(stopTime)];
            end
            t1=struct2cell(tmpcsvdata);
            %disp(length(t1))
            sortedtime=sort(time);
            previousvalue=struct;
            for t=1:length(sortedtime)
                fprintf(fileID,[num2str(sortedtime(t)),',']);
                %fprintf(fileID,[char(sortedtime(t)),',']);
                listcount=1;
                for i=1:length(t1)
                    tmp1=t1{i};
                    if(iscell(tmp1))
                        %disp("length is :" + length(tmp1))
                        found=false;
                        for k=1:length(tmp1)
                            if(sortedtime(t)==tmp1{k}{1})
                                %disp(sortedtime(t)+ "=>" + tmp1{k}{1})
                                data=tmp1{k}{2};
                                %disp(sortedtime(t)+ "=>" + data)
                                fprintf(fileID,[num2str(data),',']);
                                %pfieldname=matlab.lang.makeValidName(string(listcount));
                                pfieldname="x"+string(listcount);
                                previousvalue.(pfieldname)=data;
                                tmp1(k)=[];
                                t1{i}=tmp1;
                                found=true;
                                break;
                            end
                        end
                        if(found==false)
                            %disp(previousvalue)
                            %disp(string(listcount))
                            tmpfieldname="x"+string(listcount);
                            %disp("false loop" + previousvalue.(tmpfieldname))
                            data=previousvalue.(tmpfieldname);
                            fprintf(fileID,[num2str(data),',']);
                        end
                    else
                        %disp("strings found" + t1{i})
                        %disp(class(t1{i}))
                        %fprintf(fileID,'%s',t1{i},',');
                        fprintf(fileID,[num2str(t1{i}),',']);
                    end
                    listcount=listcount+1;
                end
                fprintf(fileID,[num2str(0),'\n']);
                %disp(sortedtime(t) + "****************************")
            end
            fclose(fileID);
        end

        function simulate(obj,resultfile,simflags)
            if exist('resultfile', 'var')
                %disp(resultfile);
                if ~isempty(resultfile)
                    r=join([' -r=',char(resultfile)]);
                    obj.resultfile=replace(fullfile(obj.mattempdir,char(resultfile)),'\','/');
                else
                    r='';
                end
            else
                r='';
                obj.resultfile=replace(fullfile(obj.mattempdir,[char(obj.modelname),'_res.mat']),'\','/');
            end
            if exist('simflags', 'var')
                simflags=join([' ',char(simflags)]);
            else
                simflags='';
            end
            if(isfile(obj.xmlfile))
                if (ispc)
                    getexefile = replace(fullfile(obj.mattempdir,[char(obj.modelname),'.exe']),'\','/');
                    %disp(getexefile)
                else
                    getexefile = replace(fullfile(obj.mattempdir,char(obj.modelname)),'\','/');
                end
                curdir=pwd;
                if(isfile(getexefile))
                    cd(obj.mattempdir)
                    if(~isempty(fieldnames(obj.overridevariables)) || ~isempty(fieldnames(obj.simoptoverride)))
                        names = [fieldnames(obj.overridevariables); fieldnames(obj.simoptoverride)];
                        tmpstruct = cell2struct([struct2cell(obj.overridevariables); struct2cell(obj.simoptoverride)], names, 1);
                        fields=fieldnames(tmpstruct);
                        tmpoverride1=strings(1,length(fields));
                        overridefile = replace(fullfile(obj.mattempdir,[char(obj.modelname),'_override.txt']),'\','/');
                        fileID = fopen(overridefile,"w");
                        for i=1:length(fields)
                            if (isfield(obj.mappednames,fields(i)))
                                name=obj.mappednames.(fields{i});
                            else
                                name=fields(i);
                            end
                            tmpoverride1(i)=name+"="+tmpstruct.(fields{i});
                            fprintf(fileID,tmpoverride1(i));
                            fprintf(fileID,"\n");
                        end
                        fclose(fileID);
                        %disp(overridefile)
                        overridevar=join([' -overrideFile=',overridefile]);
                    else
                        overridevar='';
                    end

                    if(obj.inputflag==true)
                        obj.createcsvData(obj.simulationoptions.('startTime'), obj.simulationoptions.('stopTime'))
                        csvinput=join([' -csvInput=',obj.csvfile]);
                    else
                        csvinput='';
                    end

                    finalsimulationexe = [getexefile,overridevar,csvinput,r,simflags];
                    %disp(finalsimulationexe);
                    if ispc
                        omhome = obj.sessionOMHome();
                        %set dll path needed for windows simulation
                        dllpath = [replace(fullfile(omhome,'bin'),'\','/'),';',replace(fullfile(omhome,'lib/omc'),'\','/'),';',replace(fullfile(omhome,'lib/omc/cpp'),'\','/'),';',replace(fullfile(omhome,'lib/omc/omsicpp'),'\','/'),';',getenv('PATH')];
                        %disp(dllpath);
                        system(['set PATH=' dllpath ' && ' finalsimulationexe])
                    else
                        system(finalsimulationexe);
                    end
                    %obj.resultfile=replace(fullfile(obj.mattempdir,[char(obj.modelname),'_res.mat']),'\','/');
                else
                    disp("Model cannot be Simulated: executable not found")
                end
                cd(curdir)
                %disp(pwd)
            else
                disp("Model cannot be Simulated: xmlfile not found")
            end

        end

        function result = linearize(obj, lintime, simflags)
            %linearize(SeborgCSTR.ModSeborgCSTRorg,startTime=0.0,stopTime=1.0,numberOfIntervals=500,stepSize=0.002,tolerance=1e-6,simflags="-csvInput=C:/Users/arupa54/AppData/Local/Temp/jl_59DA.tmp/SeborgCSTR.ModSeborgCSTRorg.csv -override=a=2.0")
            if exist('simflags', 'var')
                simflags=join([' ',char(simflags)]);
            else
                simflags='';
            end
            % check for override variables and their associated mapping
            names = [fieldnames(obj.overridevariables); fieldnames(obj.linearOptions)];
            tmpstruct = cell2struct([struct2cell(obj.overridevariables); struct2cell(obj.linearOptions)], names, 1);
            fields=fieldnames(tmpstruct);
            tmpoverride1=strings(1,length(fields));
            overridelinearfile = replace(fullfile(obj.mattempdir,[char(obj.modelname),'_override_linear.txt']),'\','/');
            fileID = fopen(overridelinearfile,"w");
            for i=1:length(fields)
                if (isfield(obj.mappednames,fields(i)))
                    name=obj.mappednames.(fields{i});
                else
                    name=fields(i);
                end
                tmpoverride1(i)=name+"="+tmpstruct.(fields{i});
                fprintf(fileID,tmpoverride1(i));
                fprintf(fileID,"\n");
            end
            fclose(fileID);
            if(~isempty(tmpoverride1))
                tmpoverride2=join([' -overrideFile=',overridelinearfile]);
            else
                tmpoverride2='';
            end
                            
            if(obj.inputflag==true)
                obj.createcsvData(obj.linearOptions.('startTime'), obj.linearOptions.('stopTime'))
                csvinput=join([' -csvInput=',obj.csvfile]);
            else
                csvinput='';
            end
            
            if(isfile(obj.xmlfile))
                if (ispc)
                    getexefile = replace(fullfile(obj.mattempdir,[char(obj.modelname),'.exe']),'\','/');
                    %disp(getexefile)
                else
                    getexefile = replace(fullfile(obj.mattempdir,char(obj.modelname)),'\','/');
                end
            else
                disp("Linearization cannot be performed as : " + obj.xmlfile + " not found, which means the model is not buid")
            end 
            %linexpr=strcat('linearize(',obj.modelname,',',overridelinear,',','simflags=','"',csvinput,' ',tmpoverride2,'")');
            if exist('lintime', 'var')
                linruntime=join([getexefile, ' -l=', char(lintime)]);
            else
                linruntime=join([getexefile, ' -l=', char(obj.linearOptions.('stopTime'))]);
            end
            finallinearizationexe =[linruntime,tmpoverride2,csvinput,simflags];
            %disp(finallinearizationexe)    
            
            curdir=pwd;
            cd(obj.mattempdir);
            if ispc
                omhome = obj.sessionOMHome();
                %set dll path needed for windows simulation
                dllpath = [replace(fullfile(omhome,'bin'),'\','/'),';',replace(fullfile(omhome,'lib/omc'),'\','/'),';',replace(fullfile(omhome,'lib/omc/cpp'),'\','/'),';',replace(fullfile(omhome,'lib/omc/omsicpp'),'\','/'),';',getenv('PATH')];
                %disp(dllpath);
                system(['set PATH=' dllpath ' && ' finallinearizationexe])
            else
                system(finallinearizationexe);
            end
            %obj.resultfile=res.("resultFile");

            obj.linearmodelname=strcat('linearized_model');
            obj.linearfile=replace(fullfile(obj.mattempdir,[char(obj.linearmodelname),'.m']),'\','/');

            % support older openmodelica versions before OpenModelica v1.16.2
            % where linearize() generates "linear_modelname.mo" file
            if(~isfile(obj.linearfile))
                obj.linearmodelname=strcat('linear_',obj.modelname);
                obj.linearfile=replace(fullfile(obj.mattempdir,[char(obj.linearmodelname),'.m']),'\','/');
            end

            if(isfile(obj.linearfile))
                %addpath(obj.getWorkDirectory());
                % this function is called from the generated matlab code
                % linearized_model.m 
                [A, B, C, D, stateVars, inputVars, outputVars] = linearized_model();
                result = {A, B, C, D};
                obj.linearstates = replace(stateVars,{'(',')'},{'[',']'});
                obj.linearinputs = replace(inputVars,{'(',')'},{'[',']'});
                obj.linearoutputs = replace(outputVars,{'(',')'},{'[',']'});
                obj.linearFlag = true;
            else
                disp("Linearization failed: " + obj.linearfile + " not found")
                disp(obj.sendExpression("getErrorString()"))
                return;
            end
            cd(curdir);
        end

        function result = getLinearMatrix(obj)
            matrix_A=struct;
            matrix_B=struct;
            matrix_C=struct;
            matrix_D=struct;

            for i=1:length(obj.linearquantitylist)
                name=obj.linearquantitylist(i).("name");
                value= obj.linearquantitylist(i).("value");
                if( obj.linearquantitylist(i).("variability")=="parameter")
                    if(name(1)=='A')
                        tmpname=matlab.lang.makeValidName(name);
                        matrix_A.(tmpname)=value;
                    end
                    if(name(1)=='B')
                        tmpname=matlab.lang.makeValidName(name);
                        matrix_B.(tmpname)=value;
                    end
                    if(name(1)=='C')
                        tmpname=matlab.lang.makeValidName(name);
                        matrix_C.(tmpname)=value;
                    end
                    if(name(1)=='D')
                        tmpname=matlab.lang.makeValidName(name);
                        matrix_D.(tmpname)=value;
                    end
                end
            end
            FullLinearMatrix={};
            tmpMatrix_A=getLinearMatrixValues(obj,matrix_A);
            tmpMatrix_B=getLinearMatrixValues(obj,matrix_B);
            tmpMatrix_C=getLinearMatrixValues(obj,matrix_C);
            tmpMatrix_D=getLinearMatrixValues(obj,matrix_D);
            FullLinearMatrix{1}=tmpMatrix_A;
            FullLinearMatrix{2}=tmpMatrix_B;
            FullLinearMatrix{3}=tmpMatrix_C;
            FullLinearMatrix{4}=tmpMatrix_D;
            result=FullLinearMatrix;
            return;
        end

        function result = getLinearMatrixValues(~,matrix_name)
            if(~isempty(fieldnames(matrix_name)))
                fields=fieldnames(matrix_name);
                t=fields{end};

                rows_char=extractBetween(t,string(t(1:2)),"_");
                rows=str2double(rows_char);
                columns_char=extractBetween(t,string(rows_char)+"_","_");
                columns=str2double(columns_char);

                tmpMatrix=zeros(rows,columns,'double');
                for i=1:length(fields)
                    n=fields{i};

                    r_char=extractBetween(n,string(n(1:2)),"_");
                    r=str2double(r_char);
                    c_char=extractBetween(n,string(r_char)+"_","_");
                    c=str2double(c_char);

                    val=str2double(matrix_name.(fields{i}));
                    format shortG
                    tmpMatrix(r,c)=val;
                end
                result=tmpMatrix;
            else
                result=zeros(0,0);
            end
        end

        function result = getLinearInputs(obj)
            if(obj.linearFlag==true)
                %[sortedinput, index] = sort(obj.linearInputIndex);
                result=obj.linearinputs();
            else
                disp("Model is not Linearized");
            end
            return;
        end

        function result = getLinearOutputs(obj)
            if(obj.linearFlag==true)
                %[sortedoutput, index] = sort(obj.linearOutputIndex);
                result=obj.linearoutputs();
            else
                disp("Model is not Linearized");
            end
            return;
        end

        function result = getLinearStates(obj)
            if(obj.linearFlag==true)
                %[sortedstates, index] = sort(obj.linearStateIndex);
                result=obj.linearstates();
            else
                disp("Model is not Linearized");
            end
            return;
        end

        function result = getSolutions(obj,args,resultfile)
            if exist('resultfile', 'var')
                resfile = char(resultfile);
            else
                resfile = obj.resultfile;
            end
            if(isfile(resfile))
                tmp1=obj.sendExpression("readSimulationResultVars(""" + resfile + """)");
                obj.sendExpression("closeSimulationResultFile()");
                if exist('args', 'var') && ~isempty(args)
                    for i=1:length(args)
                        if (~ismember(args(i), tmp1) && ~strcmp(args(i),"time"))
                            disp(char(args(i))+ " does not exist in result file " + char(resfile));
                            return;
                        end 
                    end
                    tmp1=strjoin(cellstr(args),',');
                    tmp2=['{',tmp1,'}'];
                    simresult=obj.sendExpression("readSimulationResult(""" + resfile + ""","+tmp2+")");
                    obj.sendExpression("closeSimulationResultFile()");
                    result=simresult;
                else
                    result = tmp1;
                end
                return;
            else
                result= "Result File does not exist! " + char(resfile);
                disp(result);
                return;
            end
        end

        % function which creates valid field name as matlab
        % does not allow der(h) to be a valid name, also map
        % the changed names to mappednames struct, inorder to
        % keep track of the original names as it is needed to query
        % simulation results
        function createvalidnames(obj,name,value,structname)
            tmpname=matlab.lang.makeValidName(name);
            obj.mappednames.(tmpname)= name;
            if(strcmp(structname,'continuous'))
                obj.continuouslist.(tmpname)= value;
            end
            if(strcmp(structname,'parameter'))
                obj.parameterlist.(tmpname)= value;
            end
            if(strcmp(structname,'input'))
                obj.inputlist.(tmpname)= value;
            end
            if(strcmp(structname,'output'))
                obj.outputlist.(tmpname)= value;
            end
        end

        function result = parseExpression(obj,args)
            %final=regexp(args,'(?<=")[^"]+(?=")|[{}(),]|[a-zA-Z0-9.]+','match');
             final=regexp(args,'"(.*?)"|[{}()=]|[-+a-zA-Z0-9_.]+','match');
            %final=regexp(args,'"([^"]|\n)*"|[{}()=]|[a-zA-Z0-9.]+','match');
            if(length(final)>1)
                if(final(1)=="{" && final(2)~="{")
                    tmp3=strings(1,1);
                    count=1;
                    for i=1:length(final)
                        if(final(i)~="{" && final(i)~="}" && final(i)~="(" && final(i)~=")" && final(i)~=",")
                            value=replace(final{i},"""","");
                            tmp3(count)=value;
                            count=count+1;
                        end
                    end
                    result=tmp3;
                elseif(final(1)=="{" && final(2)=="{")
                    %result=eval(args);
                    tmpresults={1};
                    tmpcount=1;
                    count=1;
                    for i=2:length(final)-1
                        if(final(i)=="{")
                            if(isnan(str2double(final(i+1))))
                                tmp=strings(1,1);
                            else
                                tmp=[];
                            end
                        elseif(final(i)=="}")
                            tmpresults{tmpcount}=tmp;
                            tmp=[];
                            count=1;
                            tmpcount=tmpcount+1;
                        else
                            tmp(count)=final(i);
                            count=count+1;
                        end
                    end
                    result=tmpresults;
                elseif(final(1)=="record")
                    result=struct;
                    for i=3:length(final)-2
                        if(final(i)=="=")
                            value=replace(final(i+1),"""","");
                            result.(final(i-1))= value;
                        end
                    end
                elseif(final(1)=="fail")
                    result=obj.sendExpression("getErrorString()");
                else
                    %reply=final;
                    disp("returning unparsed string")
                    result=replace(args,"""","");
                    %result=args;
                end
            elseif(length(final)==1)
                result=replace(final,"""","");
            else
                disp("returning unparsed string")
                result=replace(args,"""","");
            end
        end

        function omhome = sessionOMHome(obj)
            % the installation directory of the omc of this session
            omhome = obj.omhome;
            if isempty(omhome)
                omhome = getenv('OPENMODELICAHOME');
            end
        end

        function delete(obj)
            %disp("inside delete")
            obj.sendExpression("quit()")
            obj.requester.close();
            delete(obj);
        end
    end
    methods (Static)
        % Where to find OpenModelica if several versions are installed.
        %
        % The Windows installer keeps OPENMODELICAHOME for the version selected as the
        % default one and sets OPENMODELICAHOME_<version> for each installed version, with
        % every character of the version that is not a letter or a digit replaced by an
        % underscore: version 1.27.0 is found via OPENMODELICAHOME_1_27_0.

        function name = versionEnvName(version)
            % name of the environment variable with the installation directory of a version,
            % a leading v (as in the git tag v1.27.0) is ignored
            version = strtrim(char(version));
            if ~isempty(regexp(version, '^[vV][0-9]', 'once'))
                version = version(2:end);
            end
            name = ['OPENMODELICAHOME_', regexprep(version, '[^0-9A-Za-z]', '_')];
        end

        function vars = environmentVersions()
            % the environment variables OPENMODELICAHOME_<version> as a N x 2 cell array of
            % names and values
            vars = cell(0,2);
            if ispc
                [status, out] = system('set OPENMODELICAHOME_');
            else
                [status, out] = system('env | grep -i "^OPENMODELICAHOME_"');
            end
            if status ~= 0
                return;
            end
            lines = regexp(out, '\r?\n', 'split');
            for i = 1:numel(lines)
                tok = regexp(lines{i}, '^([^=]+)=(.*)$', 'tokens', 'once');
                if ~isempty(tok) && strncmpi(tok{1}, 'OPENMODELICAHOME_', 17)
                    vars(end+1,:) = {tok{1}, strtrim(tok{2})}; %#ok<AGROW>
                end
            end
        end

        function key = versionSortKey(name)
            % Sort key of a name OPENMODELICAHOME_<version>, the newest version has the
            % highest key: [major minor patch kind numbers...].
            % The version is <major>_<minor>_<patch> followed by nothing for a release
            % (1_27_0, kind 1), by a pre-release part for a build before that release
            % (1_28_0_dev_1962_g6e348e217c, kind 0) or by the number of commits for a build
            % after that release (1_27_0_5_g0123456789, kind 2). The numbers that follow
            % decide between two builds of the same kind.
            key = zeros(1,8);
            parts = strsplit(name(18:end), '_');
            isnum = false(1,numel(parts));
            for i = 1:numel(parts)
                isnum(i) = ~isempty(parts{i}) && all(isstrprop(parts{i}, 'digit'));
            end
            n = 0;
            while n < 3 && n < numel(parts) && isnum(n+1)
                n = n + 1;
                key(n) = str2double(parts{n});
            end
            rest = parts(n+1:end);
            restnum = isnum(n+1:end);
            if isempty(rest)
                key(4) = 1;
            elseif restnum(1)
                key(4) = 2;
            end
            numbers = rest(restnum);
            for i = 1:min(4,numel(numbers))
                key(4+i) = str2double(numbers{i});
            end
        end

        function result = hasOMC(omhome)
            % whether there is an omc executable in the installation directory
            result = exist(fullfile(omhome,'bin','omc.exe'), 'file') == 2 || exist(fullfile(omhome,'bin','omc'), 'file') == 2;
        end

        function versions = installedVersions(vars)
            % The installed OpenModelica versions, newest first, as a N x 2 cell array of the
            % names of the environment variables OPENMODELICAHOME_<version> and the
            % installation directories. Variables which point to a directory without an omc
            % executable are left out.
            if nargin < 1
                vars = OMMatlab.environmentVersions();
            end
            versions = cell(0,2);
            keys = zeros(0,8);
            for i = 1:size(vars,1)
                if ~isempty(vars{i,2}) && OMMatlab.hasOMC(vars{i,2})
                    versions(end+1,:) = vars(i,:); %#ok<AGROW>
                    keys(end+1,:) = OMMatlab.versionSortKey(vars{i,1}); %#ok<AGROW>
                end
            end
            if ~isempty(versions)
                [~, order] = sortrows(keys, -(1:8));
                versions = versions(order,:);
            end
        end

        function omhome = locateOMHome(version, vars, defaulthome, windows)
            % The installation directory of the OpenModelica to use, '' for omc from PATH.
            % The first one that applies:
            %  1. version: OPENMODELICAHOME_<version>, or the newest
            %     OPENMODELICAHOME_<version>... if only the start of a version is given
            %     ('1.27' for the newest 1.27.x). An error if that version is not installed.
            %  2. on Windows, OPENMODELICAHOME, if there is an omc executable in it
            %  3. on Windows, the newest OPENMODELICAHOME_<version>
            %  4. omc from PATH
            % vars, defaulthome and windows default to the environment variables
            % OPENMODELICAHOME_<version>, OPENMODELICAHOME and ispc.
            if nargin < 1
                version = '';
            end
            if nargin < 2
                vars = OMMatlab.environmentVersions();
            end
            if nargin < 3
                defaulthome = getenv('OPENMODELICAHOME');
            end
            if nargin < 4
                windows = ispc;
            end
            version = char(version);
            omhome = '';
            versions = OMMatlab.installedVersions(vars);

            if ~isempty(version)
                name = OMMatlab.versionEnvName(version);
                index = find(strcmpi(versions(:,1), name), 1);
                if isempty(index)
                    % versions are sorted, newest first
                    index = find(strncmpi(versions(:,1), [name, '_'], length(name)+1), 1);
                end
                if isempty(index)
                    if isempty(versions)
                        installed = 'none';
                    else
                        installed = strjoin(versions(:,1)', ', ');
                    end
                    error('OMMatlab:versionNotFound', 'Cannot find OpenModelica version "%s": no environment variable %s or %s_*. Installed versions: %s', version, name, name, installed);
                end
                omhome = versions{index,2};
                return;
            end

            if windows
                % Without versioned installations the path is used as it is, as it always
                % was. With them, a path left behind by an uninstalled version is skipped.
                if ~isempty(defaulthome) && (isempty(versions) || OMMatlab.hasOMC(defaulthome))
                    omhome = defaulthome;
                elseif ~isempty(versions)
                    omhome = versions{1,2};
                end
            end
        end
    end
end
